"""A private test-bus NetworkManager service. Records actions without recording keys."""
import sys
import time
from pathlib import Path

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib

NM = "org.freedesktop.NetworkManager"
ROOT = "/org/freedesktop/NetworkManager"
DEV = ROOT + "/Devices/2"
APS = ROOT + "/AccessPoint/"
PROFILE = ROOT + "/Settings/"
ACTIVE = ROOT + "/ActiveConnection/1"
DEVIF = NM + ".Device"
WIFI = DEVIF + ".Wireless"
APIF = NM + ".AccessPoint"
SETTINGS = NM + ".Settings"
KEY = "synthetic'\\\\ phrase"
NAMES = [b"First", b"Desk'One", b"OpenFixture", b"Desk\xff", b"Mismatch"]
security = [0x108,0x108,0,0x108,0x108]
P = dbus.ObjectPath
U = dbus.UInt32


class Fixture:
    def __init__(self, log):
        self.log = log
        self.active = 1
        self.scan = 200
        self.ready = False
        self.device_reads = 0
        self.channel_sample = 0
        self.frequency = 2412

    def record(self, event):
        with self.log.open("a") as f:
            print(event,file=f)


class Props(dbus.service.Object):
    def __init__(self, service, path, provider):
        super().__init__(service,path)
        self.provider = provider

    @dbus.service.method("org.freedesktop.DBus.Properties",in_signature="s",out_signature="a{sv}")
    def GetAll(self, interface):
        return self.provider(str(interface))


class Root(dbus.service.Object):
    @dbus.service.method(NM,out_signature="ao")
    def GetDevices(self):
        state.device_reads = 0
        if Path("trace-health").exists():
            state.record(f"request {time.monotonic_ns()}")
            hold = Path("hold-health")
            if hold.exists():
                deadline = time.monotonic() + 2.7
                while hold.exists() and time.monotonic() < deadline:
                    time.sleep(.01)
        return [DEV]

    @dbus.service.method(NM,in_signature="o")
    def DeactivateConnection(self, active):
        assert active == ACTIVE
        state.record("release guest")
        if Path("delay-drop").exists():
            def disconnect():
                Path("device-state").write_text("30")
                state.record("link dropped")
                return False
            GLib.timeout_add(350, disconnect)

    @dbus.service.method(NM,in_signature="ooo",out_signature="o")
    def ActivateConnection(self, profile, dev, ap):
        assert (str(profile),str(dev),str(ap)) == (PROFILE+"1",DEV,"/")
        state.active=2
        if Path("trace-health").exists():
            Path("device-state").write_text("100")
        state.record("named")
        return P(ACTIVE)

    @dbus.service.method(NM,in_signature="a{sa{sv}}ooa{sv}",out_signature="ooa{sv}")
    def AddAndActivateConnection2(self, settings, dev, ap, options):
        assert dev == DEV and options == {"persist":"volatile"}
        conn = settings["connection"]
        assert conn["type"] == "802-11-wireless" and not conn["autoconnect"]
        ssid=bytes(settings["802-11-wireless"]["ssid"])
        index=NAMES.index(ssid)+1
        assert ap == APS+str(index)
        if ssid==b"OpenFixture":
            assert "802-11-wireless-security" not in settings
        else:
            sec=settings["802-11-wireless-security"]
            assert sec["key-mgmt"]=="wpa-psk" and list(sec["proto"])==["rsn"]
            assert list(sec["pairwise"])==["ccmp"] and sec["psk"]==KEY
        state.record("guest "+str(index))
        if index==1:
            raise dbus.exceptions.DBusException("fixture refusal",name=NM+".Failed")
        if Path("trace-health").exists():
            Path("device-state").write_text("100")
        state.active=1 if index==5 else index
        return P(PROFILE+"99"),P(ACTIVE),dbus.Dictionary({},signature="sv")


class Radio(Props):
    @dbus.service.method(WIFI,in_signature="a{sv}")
    def RequestScan(self, options):
        assert not options
        state.ready=False
        if state.log.with_name("hold-scan").exists():
            state.record("scan waiting")
            return
        def complete():
            state.scan+=1
            state.ready=True
            state.record("scan finished")
            return False
        GLib.timeout_add(350,complete)

    @dbus.service.method(WIFI,out_signature="ao")
    def GetAllAccessPoints(self):
        assert state.ready, "scan published before LastScan changed"
        return [P(APS+str(i+1)) for i in range(len(NAMES))]


class Profiles(dbus.service.Object):
    @dbus.service.method(SETTINGS,out_signature="ao")
    def ListConnections(self):
        hold = Path("hold-profile-list")
        if hold.exists():
            state.record("profile lookup pending")
            deadline = time.monotonic() + 2.8
            while hold.exists() and time.monotonic() < deadline:
                time.sleep(.01)
        return [PROFILE+"1",PROFILE+"2"]


class Profile(dbus.service.Object):
    def __init__(self,service,i):
        super().__init__(service,PROFILE+str(i))
        self.i=i

    @dbus.service.method(SETTINGS+".Connection",out_signature="a{sa{sv}}")
    def GetSettings(self):
        if self.i==2:
            return {"connection":{"id":"wired-hidden","type":"802-3-ethernet"}}
        return {"connection":{"id":"Saved Desk","type":"802-11-wireless"},
                "802-11-wireless":{"ssid":dbus.ByteArray(NAMES[1])}}


def device(iface):
    if iface==DEVIF:
        phase = int(Path("device-state").read_text()) if Path("device-state").exists() else 100
        state.device_reads += 1
        # The adapter picker reads the device once; status then queries it again.
        if Path("trace-samples").exists() and state.device_reads == 2:
            state.record(f"sample {phase}")
            hold = Path("hold-status-reply")
            if hold.exists():
                state.record(f"held status {phase}")
                deadline = time.monotonic() + 2.7
                while hold.exists() and time.monotonic() < deadline:
                    time.sleep(.01)
        return {"Interface":"wlan-test","DeviceType":U(2),"State":U(phase),"ActiveConnection":P(ACTIVE)}
    assert iface==WIFI
    sequence = Path("channel-sequence")
    if sequence.exists():
        values = [int(x) for x in sequence.read_text().split()]
        state.frequency = values[state.channel_sample % len(values)]
        state.channel_sample += 1
        state.record(f"channel {time.monotonic_ns()} {state.frequency}")
        if state.frequency < 0:
            return {"ActiveAccessPoint": P("/")}
    return {"LastScan":dbus.Int64(state.scan),"ActiveAccessPoint":P(APS+str(state.active))}


def ap(i,iface):
    assert iface==APIF
    frequency = {"Frequency": U(state.frequency)} if state.frequency > 0 else {}
    return {**frequency,"Ssid":dbus.ByteArray(NAMES[i]),"Strength":dbus.Byte(73),"Mode":U(2),
            "Flags":U(1 if security[i] else 2),"WpaFlags":U(0),"RsnFlags":U(security[i])}


if __name__=="__main__":
    # Only take this name on the private session bus the test launched.
    DBusGMainLoop(set_as_default=True)
    address=sys.argv[1]
    if not address.startswith("unix:path="+str(Path.cwd()/"test-bus")+",guid="):
        raise ValueError("Expected the test's private bus socket.")
    connection=dbus.bus.BusConnection(address)
    service=dbus.service.BusName(NM,bus=connection,do_not_queue=True)
    state=Fixture(Path(sys.argv[2]))
    objects=[Root(service,ROOT),Radio(service,DEV,device),Profiles(service,ROOT+"/Settings"),
             Props(service,ACTIVE,lambda iface: {"State":U(2)}),Profile(service,1),Profile(service,2)]
    objects.extend(Props(service,APS+str(i+1),lambda iface,i=i: ap(i,iface)) for i in range(len(NAMES)))
    print("READY",flush=True)
    GLib.MainLoop().run()
