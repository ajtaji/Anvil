#!/usr/bin/env python3
"""Brings the UI of the Neon Arcade Display Engine over to Anvil.

    python tools/import_neon_engine.py ENGINE_CHECKOUT           writes Anvil/Graphics/Engine/Gl*.pbi and the gallery
    python tools/import_neon_engine.py ENGINE_CHECKOUT --check   says whether they are what that checkout gives

The engine (github.com/ajtaji/Neon-Arcade-Dispay-Engine, MIT) is a desktop program's: OpenGL and a
window lie under it. Its UI, the standard one and the Flutter-style one, touches them in some forty
functions only. Those are left out here, and Anvil/Graphics/Engine/anvil_host*.pbi has them for
Anvil's graphics and input services. Everything else is the engine's text, unchanged but for this:

- the parts for Windows and Linux go, and the include lines name files of this tree;
- clipping to round corners asks the host for a stencil by three calls instead of OpenGL's own;
- four procedures have a pointer and a variable of one name, which are one variable in this language:
  the pointers get another name;
- structures have their fields where the processor can read them (Align #PB_Structure_AlignC);
- the pointer's shape is remembered and not set on a window's gadget;
- CopyStructure, which this language has not, becomes a procedure that copies field by field, and the one
  structure made for a moment is a variable of the host's;
- a piece of a text is taken by its bytes, as the engine's places in a text are bytes here (nahPiece).

The engine's own gallery comes along as RaspberryPi4/Examples/UiGallery/ui_gallery.pi4: its screens and its loop are
the engine's text, and only the window around them and the way the avatar's picture is kept are Anvil's. The World page waits for fonts with its letters.

A change of the UI itself belongs into the engine; then run this again.
"""
import re
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'Anvil/Graphics/Engine'
GALLERY = ROOT / 'RaspberryPi4/Examples/UiGallery/ui_gallery.pi4'
FILES = ['GlBidi', 'GlUIChrome', 'GlUIFlutter', 'GlUIFlutterNav', 'GlUIFlutterExtra', 'GlUIFlutterPro',
         'GlUIFlutterEdit', 'GlUIFlutterView', 'GlUIFlutterHost', 'GlUIFlutterAccess']
HOST = {   # the functions the host has
    'GlUIChrome': 'Neon_PointsForPixelHeight Neon_CreateFontPx nbFaceSeen nbFacesFind nbFaceOf Neon_FaceList Neon_FaceInstalled '
                  'Neon_SystemFace Neon_FontFolder Neon_SetFaces Neon_UseFaceSet Neon_ChromeFonts Neon_PhysWinWidth '
                  'Neon_PhysWinHeight nbScissor Neon_ScissorClear nbDraw nbClipGet nbClipPut Neon_Box Neon_IsJoinedUnit',
    'GlUIFlutter': 'nfVertexSource nfFragmentSource nfCompileShader nfUniformLoc NeonF_Init NeonF_Shutdown nfDrawQuad '
                   'nfDrawTexturedCircle nfDrawGlassQuad nfDrawMirrorQuad',
    'GlUIFlutterHost': 'NeonF_HostEvent NeonF_HostDrop nfIsFinger',
    'GlUIFlutterPro': 'NeonF_TextMirrored nfFontEven nfFacesNow NeonF_HostFit',
    'GlUIFlutterAccess': 'nfAccWake',
}
RENAMED = [('GlUIFlutter', 'nfHide', 'H'), ('GlUIFlutter', 'nfHideRow', 'H'), ('GlUIFlutterAccess', 'nfAccPiece', 'AB'),
           ('GlUIFlutterView', 'NeonF_Measure', 'HW')]


def bare(s):
    return re.sub(r'(?m);.*$', '', re.sub(r'"[^"\n]*"', '""', s))


def without_systems(s):
    """What is built for one of the PC's systems only, at file level."""
    out, depth = [], 0
    for line in s.split('\n'):
        if depth == 0 and re.match(r'CompilerIf #PB_Compiler_OS = #PB_OS_(Windows|Linux)', line):
            depth = 1
        elif depth:
            depth += 1 if re.match(r'\s*CompilerIf\b', line) else -1 if re.match(r'\s*CompilerEndIf\b', line) else 0
        else:
            out.append(line)
    return '\n'.join(out)


def once(s, a, b, what):
    if s.count(a) != 1:
        sys.exit('%s: found %d times, and once is expected: the engine has changed there' % (what, s.count(a)))
    return s.replace(a, b)


def cut(s, start, end, new, what):
    a = s.find(start)
    b = s.find(end, a)
    if a < 0 or b < 0:
        sys.exit(what + ': not found: the engine has changed there')
    return s[:a] + new + s[b:]


def stencil(s):
    s = once(s, '  Protected stBits.l = 0\n  glGetIntegerv_(#GL_STENCIL_BITS, @stBits)\n  Protected useSt.b = Bool(stBits > 0)\n',
             '  Protected useSt.b = nfStencilReady()\n', 'the stencil of a clip')
    s = cut(s, '    If nfClipDepth = 1\n      glEnable_(#GL_STENCIL_TEST)', '    nfDrawQuad(X - 1.0, Y - 1.0, W + 2.0, H + 2.0, X + W * 0.5, Y + H * 0.5,\n               5,',
            '    nfStencilShape(nfClipDepth - 1, #True)\n', 'a clip begins')
    s = once(s, '    glColorMask_(#GL_TRUE, #GL_TRUE, #GL_TRUE, #GL_TRUE)\n    glStencilMask_(0)\n    glStencilFunc_(#GL_EQUAL, nfClipDepth, $FF)\n'
                '    glStencilOp_(#GL_KEEP, #GL_KEEP, #GL_KEEP)\n', '    nfStencilInside(nfClipDepth)\n', 'inside a clip')
    s = cut(s, '    glColorMask_(#GL_FALSE', '    nfDrawQuad(ox - 1.0', '    nfStencilShape(nfClipDepth, #False)\n', 'a clip ends')
    s = once(s, '    glColorMask_(#GL_TRUE, #GL_TRUE, #GL_TRUE, #GL_TRUE)\n    glStencilMask_(0)\n', '', 'after a clip')
    return cut(s, '  If nfClipDepth > 0\n    If useSt\n      glStencilFunc_', 'EndProcedure',
               '  If useSt : nfStencilInside(nfClipDepth) : EndIf\n', 'back in the clip around it')


def brought(engine, name, commit):
    s = (engine / (name + '.pbi')).read_text(encoding='utf-8-sig').replace('\r\n', '\n')
    for p in HOST.get(name, '').split():
        s, n = re.subn(r'(?ms)^Procedure(?:C)?(?:\.\w+)? %s\(.*?^EndProcedure[^\n]*\n' % re.escape(p), '', s)
        if n == 0:
            sys.exit('%s has no procedure %s any more' % (name, p))
    s = without_systems(s)
    s = re.sub(r'(?m)^\s*XIncludeFile #PB_Compiler_FilePath \+ "(Gl\w+)\.pbi".*\n?',
               lambda m: 'XIncludeFile "Anvil/Graphics/Engine/%s.pbi"\n' % m[1] if m[1] in FILES else '', s)
    if name == 'GlUIFlutter':
        s = stencil(s)
    if name == 'GlUIFlutterHost':
        s = cut(s, '  CompilerIf #PB_Compiler_OS = #PB_OS_Linux : nlAttach()', '\n  NeonF_CursorShape = nfCursorFind()', '', 'the input method of Linux')
        s = cut(s, '  If NeonF_CursorAuto And NeonF_CursorShape <> nfCursorMade', 'EndProcedure', '  nfCursorMade = NeonF_CursorShape\n', "the pointer's shape")
    for f, proc, names in RENAMED:
        if f == name:
            m = re.search(r'(?ms)^Procedure(?:\.\w+)? %s\(.*?^EndProcedure' % proc, s) or sys.exit('%s has no %s' % (f, proc))
            body = m[0]
            for n in names:
                body = re.sub(r'\*%s\b' % n, '*%sPtr' % n, body)
            s = s[:m.start()] + body + s[m.end():]
    s = re.sub(r'\bPeekS\(', 'nahPiece(', s)
    s = re.sub(r'(?m)^(Structure \w+)[ \t]*(?=;|$)', r'\1 Align #PB_Structure_AlignC ', s)
    s = re.sub(r'(?m)(Align #PB_Structure_AlignC) $', r'\1', s)
    s = s.replace('AllocateStructure(nfEditState)', 'nahScratchEdit()').replace('FreeStructure(*S)', 'nahScratchDone()')
    left = set(re.findall(r'\bgl[A-Z]\w*_?\s*(?=\()', bare(s)))
    if left:
        sys.exit('%s still calls OpenGL: %s' % (name, ' '.join(sorted(left))))
    head = ('; SPDX-License-Identifier: MIT\n'
            '; %s.pbi of the Neon Arcade Display Engine, commit %s, brought over by\n'
            '; tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;\n'
            '; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.\n' % (name, commit))
    return head + re.sub(r'\n{3,}', '\n\n', s).rstrip() + '\n'


def copies(texts):
    """A procedure for every structure CopyStructure is asked for, and the calls turned to them."""
    whole, made = '\n'.join(texts.values()), []
    for kind in sorted(set(re.findall(r'CopyStructure\(.*?, (\w+)\)', whole))):
        m = re.search(r'(?ms)^Structure %s\b[^\n]*\n(.*?)^EndStructure' % kind, whole) or sys.exit('no structure ' + kind)
        fields = []
        for part in re.split(r'[\n:]', bare(m[1])):
            f = re.fullmatch(r'\s*(\*?\w+)(?:\.\w+)?\s*', part)
            if f:
                fields.append(f[1].lstrip('*'))
            elif part.strip():
                sys.exit('the field "%s" of %s: CopyStructure knows none like it' % (part.strip(), kind))
        made.append('Procedure nahCopy_%s(*from.%s, *to.%s)\n' % (kind, kind, kind) + ''.join('  *to\\%s = *from\\%s\n' % (f, f) for f in fields) + 'EndProcedure\n')
    for name in texts:
        texts[name] = re.sub(r'CopyStructure\((.*?), (\w+)\)', r'nahCopy_\2(\1)', texts[name])
    return '; SPDX-License-Identifier: MIT\n; Written by tools/import_neon_engine.py: the copies of structures the engine makes with CopyStructure.\n' + ''.join(made)


# The engine's gallery works its avatar's picture out and makes an OpenGL texture of it. The same picture, kept by Anvil.
AVATAR = '''Global Dim AvatarPixels.a[64 * 64 * 4]
Procedure GalleryAvatar()
  Protected x.i, y.i, at.i, fx.f, fy.f, ring.f
  For y = 0 To 63
    For x = 0 To 63
      fx = x / 63.0 : fy = y / 63.0
      ring = 0.5 + 0.5 * Sin(Sqr((fx - 0.5) * (fx - 0.5) + (fy - 0.5) * (fy - 0.5)) * 18.0)
      AvatarPixels[at] = Int((0.20 + 0.65 * fx) * 255.0) : AvatarPixels[at + 1] = Int((0.35 + 0.55 * fy) * 255.0)
      AvatarPixels[at + 2] = Int((0.55 + 0.40 * ring) * 255.0) : AvatarPixels[at + 3] = 255
      at + 4
    Next
  Next
  AvatarTex = NeonApp_Picture(@AvatarPixels[0], 64, 64)
EndProcedure

'''


def gallery(engine, commit):
    """The engine's FlutterGallery as a program for the board."""
    s = (engine / 'examples/FlutterGallery.pb').read_text(encoding='utf-8-sig').replace('\r\n', '\n')
    a, b, c = s.index('#FG_W = 1280'), s.index('; --- Window setup ---'), s.index('  ; Top Material AppBar')
    head, loop = s[a:b], s[c:s.index('  NeonF_OverlayEnd()\n', c)]
    head = cut(head, 'Procedure CreateProceduralAvatarTex()', 'Procedure ApplyTheme()', AVATAR, 'the picture of an avatar')
    head = without_systems(head.replace('CompilerIf #PB_Compiler_OS = #PB_OS_Windows\n  Global WordReader.s = "Ctrl + Windows + Enter starts and stops Narrator."\nCompilerElse\n'
                                        '  Global WordReader.s = "Super + Alt + S starts and stops Orca."\nCompilerEndIf\n', ''))
    head = cut(head, '; Screen 8 states (Languages)', '; Screen 6 states (Charts)', '', "the World page's words")
    head = head[:head.index('Procedure DrawWorldScreen(')]
    # a face is the board's: there is one to pick
    head = cut(head, '    If Neon_FaceInstalled(FaceTxt\\s)', '  EndIf\n  NeonF_NameNext(', '    StatusMsg = "Font: " + FaceTxt\\s\n', 'the picked font')
    head = once(head, '    Neon_UseFaceSet(#NEON_FACES_SYSTEM) : FaceTxt\\s = Neon_FaceUI', '    FaceTxt\\s = "Lato"', "the system's font")
    head = head.replace('Font: " + Neon_FaceUI', 'Font: Lato"')
    # what is done once stands in a procedure, not between the variables
    out, once_only, depth = [], [], 0
    for line in head.split('\n'):
        if re.match(r'(Procedure|Macro)\b', line):
            depth = 1
        top = depth == 0 and re.match(r'(For |Next\b|  \w|[A-Za-z]\w*(\\\\\w+|\(\w+\)) = )', line)
        (once_only if top else out).append(line)
        if re.match(r'End(Procedure|Macro)\b', line):
            depth = 0
    for a, b in (('|Text|World"', '|Text"'), ('Str(#NEONF_ICON_EDIT) + "|" + Str(#NEONF_ICON_GLOBE)', 'Str(#NEONF_ICON_EDIT)'),
                 ('      Case 8 : DrawWorldScreen(U(114) + moveX, U(76))\n', '')):
        loop = once(loop, a, b, 'the World page')
    loop = re.sub(r'.*"Languages & Reader".*\n', '', loop)
    declared = re.findall(r'(?m)^\s*Define (.*)$', loop)
    loop = re.sub(r'(?m)^(\s*)Define (leadClick\.i = 0, barAct\.i = 0)$', r'\1leadClick = 0 : barAct = 0', loop)
    loop = re.sub(r'(?m)^\s*Define shown\.i, moveX\.f\n', '', loop)
    if len(declared) != 2 or 'Define' in loop:
        sys.exit('the gallery has other variables in its loop than it had')
    return """; SPDX-License-Identifier: MIT
; The gallery of the Neon Arcade Display Engine (examples/FlutterGallery.pb, commit %s) on Anvil,
; brought over by tools/import_neon_engine.py. Copyright (c) 2026 Neon Arcade Display Engine contributors;
; its license is licenses/Neon-Arcade-MIT.txt. Do not change it here.
;
; Every widget of the kit on eight pages, for a finger, a mouse and a keyboard. Three dots, top right, Quit ends it.
; Build: PureMetalForge --compile ui_gallery.pi4 -t pi4 --entry-returns --wants-services --load-addr 0x00A00000
;        --stack-addr 0x05F00000
EnableExplicit
EnableFloatingPoint
XIncludeFile "Anvil/Graphics/Engine/anvil_ui.pbi"

%s
Procedure GalleryStart()
%s
  FaceNames = "Lato" : FaceTxt\\s = "Lato" : FaceCaret = 4
  GalleryAvatar()
EndProcedure

Procedure.i Main(services.i)
  Protected leadClick.i, barAct.i, shown.i, moveX.f
  ; the pages are written in the units of a 1280 x 720 window; U() makes pixels of this screen of them
  If NeonApp_Open(services, 0.0, #FG_W, #FG_H) = #False : ProcedureReturn NeonApp_Error() : EndIf
  GalleryStart()
  Repeat
    ApplyTheme()
    NeonApp_FrameBegin()

%s
  Until NeonApp_FrameEnd() = #False Or Quit
  NeonApp_Close()
  ProcedureReturn NeonApp_Error()
EndProcedure
""".replace('\\\\', '\\') % (commit, '\n'.join(out).strip() + '\n', '\n'.join('  ' + x for x in once_only if x.strip()), loop.rstrip().replace('\n  ', '\n    ').replace('  ; Top', '    ; Top', 1))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    engine = Path(sys.argv[1])
    commit = subprocess.run(['git', '-C', str(engine), 'rev-parse', '--short=10', 'HEAD'], capture_output=True, text=True, check=True).stdout.strip()
    check, bad = '--check' in sys.argv, 0
    texts = {name: brought(engine, name, commit) for name in FILES}
    texts['anvil_copies'] = copies(texts)
    texts['gallery'] = gallery(engine, commit)
    for name, new in texts.items():
        to = GALLERY if name == 'gallery' else OUT / (name + '.pbi')
        if check:
            same = to.exists() and to.read_text(encoding='utf-8').replace('\r\n', '\n') == new
            bad += not same
            print('%-22s %s' % (name, 'as it is there' if same else 'DIFFERS'))
        else:
            to.parent.mkdir(parents=True, exist_ok=True)
            to.write_text(new, encoding='utf-8', newline='\n')
            print('%-22s %5d lines' % (name, new.count('\n')))
    return 1 if bad else 0


if __name__ == '__main__':
    sys.exit(main())
