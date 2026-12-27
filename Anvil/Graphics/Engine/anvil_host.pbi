; SPDX-License-Identifier: MIT
; ======================================================================
;  THE GROUND UNDER THE NEON ARCADE DISPLAY ENGINE'S UI, ON ANVIL
; ======================================================================
;  The engine's UI files beside this one (Gl*.pbi) are the desktop's own,
;  brought over by tools/import_neon_engine.py. There, OpenGL and the PC's
;  window lie under them; here, Anvil's graphics and input services do. This
;  file comes before them and has the constants, structures and variables
;  they expect to find; anvil_host_draw.pbi comes after them and has the
;  functions. anvil_ui.pbi includes everything in order.
;
;  A text here is UTF-8, and Len, Left and Mid count its bytes. The engine
;  never cuts a text without asking Neon_IsJoinedUnit whether the unit at the
;  cut belongs to the one before it; here that is every byte inside a letter.
; ----------------------------------------------------------------------
#Null = 0 : #True = 1 : #False = 0

; A system that is none of the desktop's: their parts are not built.
#PB_OS_Windows = 1 : #PB_OS_Linux = 2 : #PB_OS_MacOS = 3 : #PB_Compiler_OS = 99
#PB_Processor_x64 = 4 : #PB_Processor_Arm64 = 7 : #PB_Compiler_Processor = 7

; Keys by the desktop's numbers: the engine's widgets ask for these.
#PB_Shortcut_Back = 8 : #PB_Shortcut_Tab = 9 : #PB_Shortcut_Return = 13 : #PB_Shortcut_Escape = 27 : #PB_Shortcut_Space = 32
#PB_Shortcut_PageUp = 33 : #PB_Shortcut_PageDown = 34 : #PB_Shortcut_End = 35 : #PB_Shortcut_Home = 36
#PB_Shortcut_Left = 37 : #PB_Shortcut_Up = 38 : #PB_Shortcut_Right = 39 : #PB_Shortcut_Down = 40
#PB_Shortcut_Insert = 45 : #PB_Shortcut_Delete = 46
#PB_Shortcut_A = 65 : #PB_Shortcut_C = 67 : #PB_Shortcut_V = 86 : #PB_Shortcut_X = 88 : #PB_Shortcut_Y = 89 : #PB_Shortcut_Z = 90
#GL_Key_Shift = 16 : #GL_Key_Control = 17 : #GL_Key_Alt = 18
#PB_Font_Bold = 1 : #PB_Font_Italic = 2
#PB_Round_Down = 0 : #PB_Round_Up = 1 : #PB_Round_Nearest = 2
#PB_Window_InnerCoordinate = 1
#PB_Cursor_Default = 0 : #PB_Cursor_IBeam = 1 : #PB_Cursor_Hand = 2 : #PB_Cursor_LeftRight = 3 : #PB_Cursor_UpDown = 4
#PB_Cursor_Arrows = 5 : #PB_Cursor_Cross = 6 : #PB_Cursor_Busy = 7 : #PB_Cursor_Denied = 8
#PB_Cursor_LeftUpRightDown = 9 : #PB_Cursor_LeftDownRightUp = 10
#GLF_EMPTY = 0 : #GLF_RESIDENT = 1 : #GLF_BLANK = 2 : #GLF_TOFU = 3

; The one-field structures of the desktop's language.
Structure Integer Align #PB_Structure_AlignC
  i.i
EndStructure
Structure Float Align #PB_Structure_AlignC
  f.f
EndStructure
Structure Long Align #PB_Structure_AlignC
  l.l
EndStructure
Structure Byte Align #PB_Structure_AlignC
  b.b
EndStructure
Structure Word Align #PB_Structure_AlignC
  w.w
EndStructure
Structure Unicode Align #PB_Structure_AlignC
  u.u
EndStructure
Structure Character Align #PB_Structure_AlignC
  c.a                                  ; a unit of a text: here a byte
EndStructure
Structure String Align #PB_Structure_AlignC
  s.s
EndStructure

; A font: one of the board's faces at a size, by the graphics service's number.
Structure GLFont Align #PB_Structure_AlignC
  Handle.i
  Pixels.i
  LineHeight.f
  Style.i
  SnapToPixel.b
EndStructure

; The canvas is the screen, one unit a pixel, unless the program says otherwise.
Global Util_BaseWidth.f = 1280.0, Util_BaseHeight.f = 800.0, Util_WinWidth.f = 1280.0, Util_WinHeight.f = 800.0
Global Util_MainWindowID.i = 0, Util_MainGadgetID.i = 0
Global GL_ViewportX.i, GL_ViewportY.i, GL_ViewportW.i = 1280, GL_ViewportH.i = 800
Global GL_StatDrawCalls.i, GL_StatBufferUploads.i, GL_StatTextDraws.i, GL_StatGlyphs.i, GL_StatTextCalls.i
Global GLF_Clock.i

XIncludeFile "Anvil/Math/float32.pbi"
XIncludeFile "Anvil/Hal/neon_service_api.pbi"
XIncludeFile "Anvil/Graphics/neon_service_client.pbi"
XIncludeFile "Anvil/Graphics/neon_service_mapping.pbi"
XIncludeFile "Anvil/Graphics/neon_service_targets.pbi"
XIncludeFile "Anvil/Graphics/neon_service_glass.pbi"
XIncludeFile "Anvil/Hal/input_service_client.pbi"
