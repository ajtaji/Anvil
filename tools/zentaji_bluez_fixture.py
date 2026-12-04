"""BlueZ protocol fixture for the private guest-command test bus."""
from pathlib import Path
import sys
import time

import dbus
import dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib


ADAPTER = "org.bluez.Adapter1"
DEVICE = "org.bluez.Device1"
COLD = "/org/bluez/hci0"
LIVE = "/org/bluez/hci1"
PROPS = "org.freedesktop.DBus.Properties"


class Adapter(dbus.service.Object):
    def __init__(self, bus):
        super().__init__(bus, LIVE)
        self.scanning = False
        self.discovered = False

    @dbus.service.method(ADAPTER, in_signature="a{sv}")
    def SetDiscoveryFilter(self, options):
        assert options == {"Transport": "bredr"}
        record("classic filter")

    @dbus.service.method(ADAPTER)
    def StartDiscovery(self):
        assert not self.scanning
        self.scanning = True
        record("start")
        def publish():
            self.discovered = self.scanning
            return False
        GLib.timeout_add(250, publish)

    @dbus.service.method(ADAPTER)
    def StopDiscovery(self):
        assert self.scanning
        self.scanning = False
        self.discovered = False
        record("stop")


class Device(dbus.service.Object):
    def __init__(self, bus, adapter, number, label, paired=False, confirms=True):
        self.address = f"02:00:00:00:00:{number:02X}"
        self.adapter = adapter
        self.path = adapter + "/dev_" + self.address.replace(":", "_")
        super().__init__(bus, self.path)
        self.label = label
        self.paired = paired
        self.confirms = confirms

    @dbus.service.method(DEVICE)
    def Pair(self):
        assert not self.paired
        record("pair " + self.label)
        self.paired = self.confirms

    @dbus.service.method(PROPS, in_signature="s", out_signature="a{sv}")
    def GetAll(self, interface):
        assert interface == DEVICE
        return {"Address": self.address, "Alias": self.label,
                "Adapter": dbus.ObjectPath(self.adapter),
                "Paired": self.paired, "Connected": False}


class Manager(dbus.service.Object):
    @dbus.service.method("org.freedesktop.DBus.ObjectManager", out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        hold = Path("hold-snapshot")
        if hold.exists():
            Path("snapshot-started").touch()
            deadline = time.monotonic() + 3
            while hold.exists() and time.monotonic() < deadline:
                time.sleep(.01)
            Path("snapshot-returned").touch()
        objects = {COLD: {ADAPTER: {"Alias": "Sleeping adapter", "Powered": False}},
                   LIVE: {ADAPTER: {"Alias": "Test radio", "Powered": not Path("adapter-off").exists()}}}
        for device in devices:
            if device.label != "Inquiry speaker" or radio.discovered:
                objects[device.path] = {DEVICE: device.GetAll(DEVICE)}
        return objects


if __name__ == "__main__":
    address, log = sys.argv[1:]
    if not address.startswith("unix:path=" + str(Path.cwd() / "test-bus") + ",guid="):
        raise ValueError("Expected a private test socket.")

    def record(action):
        with Path(log).open("a") as stream:
            print(action, file=stream)
        if action in ("start", "stop"):
            with Path(log).with_name("discovery-times.txt").open("a") as stream:
                print(action, time.monotonic_ns(), file=stream)

    DBusGMainLoop(set_as_default=True)
    connection = dbus.bus.BusConnection(address)
    service = dbus.service.BusName("org.bluez", bus=connection, do_not_queue=True)
    manager = Manager(service, "/")
    radio = Adapter(service)
    devices = [Device(service, LIVE, 1, "Bonded keyboard", paired=True),
               Device(service, LIVE, 2, "New mouse"), Device(service, LIVE, 3, "Unconfirmed", confirms=False),
               Device(service, COLD, 4, "Duplicate A"), Device(service, LIVE, 4, "Duplicate B"),
               Device(service, LIVE, 5, "Inquiry speaker")]
    print("READY", flush=True)
    GLib.MainLoop().run()
