; Copy the code between these two labels into generated programs.
; Only local relative branches are permitted inside the template.
; r15 is its private return link. r1 returns the key code.
ProcedureNaked.i ZfKeyTemplate(endAddress.i)
 ASM
  BNEI r1,0,zf_key_template_end
  LIQ r1,zf_key_poll
  JR r254
zf_key_template_end:
  LIQ r1,zf_key_poll_end
  JR r254
zf_key_poll:
  LIQ r2,$FFFF0000000A0000
  LD64 r3,[r2]
  ANDI r3,r3,$FFFF
  BNEI r3,11,zf_key_none
  LD64 r3,[r2+$10]
  LD64 r4,[r2+$20]
  OR r3,r3,r4
  BNEI r3,0,zf_key_none
  LI r5,32
zf_key_event:
  LD64 r3,[r2+$40]
  BEQI r3,0,zf_key_none
  ; Keep key-downs without repeat or Ctrl, Alt, GUI modifiers.
  ANDI r6,r3,$010E0100
  BNEI r6,$100,zf_key_next
  ANDI r4,r3,255
  BEQI r4,0,zf_key_next
  BLTUI r4,224,zf_key_code
  BLEUI r4,231,zf_key_next
zf_key_code:
  LI r1,32
  SHR r1,r3,r1
  BLTUI r1,32,zf_key_named
  BGTUI r1,126,zf_key_next
  JR r254
zf_key_named:
  ADDI r1,r4,256
  JR r254
zf_key_next:
  ADDI r5,r5,-1
  BNEI r5,0,zf_key_event
zf_key_none:
  LI r1,0
  JR r254
zf_key_poll_end:
  JR r254
 EndASM
EndProcedure
