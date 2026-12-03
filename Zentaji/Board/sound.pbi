; Resident s16 stereo sound. The device owns playback after publication.
#ZEN_TONE_DEVICE=$FFFF0000000B0000
#ZEN_TONE_MAX_RATE=48000
#ZEN_TONE_MAX_MS=500
#ZEN_TONE_MAX_NOTES=16
#ZEN_TONE_SEQUENCE_MS=4000
#ZEN_TONE_TAIL_MS=160
#ZEN_TONE_CAPACITY=(#ZEN_TONE_MAX_RATE*(#ZEN_TONE_SEQUENCE_MS+#ZEN_TONE_TAIL_MS))/1000+1
#ZEN_TONE_BAD=0
#ZEN_TONE_OK=1
#ZEN_TONE_BUSY=2
#ZEN_TONE_NO_DEVICE=3
#ZEN_TONE_REFUSED=4

Structure ZentajiSoundNote
 frequency.i
 milliseconds.i
EndStructure

Global Dim zenToneSamples.l[#ZEN_TONE_CAPACITY]
Global zenToneBytes.i,zenToneEnd.i
Global zenToneOldAddress.q,zenToneOldSize.q,zenToneOldFormat.q,zenToneOldWrite.q,zenToneOldPeriod.q

Procedure.i ZentajiSoundOwned()
 If zenToneBytes=0 Or PeekQ(#ZEN_TONE_DEVICE+$10)<>1 Or PeekQ(#ZEN_TONE_DEVICE+$20)<>0 : ProcedureReturn 0 : EndIf
 If PeekQ(#ZEN_TONE_DEVICE+$40)<>@zenToneSamples[0] Or PeekQ(#ZEN_TONE_DEVICE+$48)<>zenToneBytes+4 : ProcedureReturn 0 : EndIf
 If PeekQ(#ZEN_TONE_DEVICE+$50)<>$200 Or PeekQ(#ZEN_TONE_DEVICE+$68)<>zenToneBytes Or PeekQ(#ZEN_TONE_DEVICE+$70)<>0 : ProcedureReturn 0 : EndIf
 ProcedureReturn 1
EndProcedure

Procedure ZentajiSoundRestore()
 PokeQ(#ZEN_TONE_DEVICE+$40,zenToneOldAddress)
 PokeQ(#ZEN_TONE_DEVICE+$48,zenToneOldSize)
 PokeQ(#ZEN_TONE_DEVICE+$50,zenToneOldFormat)
 PokeQ(#ZEN_TONE_DEVICE+$68,zenToneOldWrite)
 PokeQ(#ZEN_TONE_DEVICE+$70,zenToneOldPeriod)
 zenToneBytes=0 : zenToneEnd=0
EndProcedure

Procedure.i ZentajiSoundStop()
 If zenToneBytes=0 : ProcedureReturn 1 : EndIf
 If ZentajiSoundOwned()=0
  zenToneBytes=0 : zenToneEnd=0
  ProcedureReturn 0
 EndIf
 PokeQ(#ZEN_TONE_DEVICE+$10,0)
 ZentajiSoundRestore()
 ProcedureReturn 1
EndProcedure

Procedure ZentajiSoundPump()
 If zenToneBytes>0
  If PeekQ(#ZEN_TONE_DEVICE+$60)>=zenToneEnd Or ZentajiSoundOwned()=0 : ZentajiSoundStop() : EndIf
 EndIf
EndProcedure

Procedure ZentajiSoundRenderNote(first.i,frames.i,rate.i,frequency.i)
 Protected ramp.i,i.i,edge.i,wave.i,sample.i,phase.q,step.q
 If frequency=0
  For i=first To first+frames-1 : zenToneSamples[i]=0 : Next
  ProcedureReturn
 EndIf
 ramp=rate/500
 If ramp>frames/2 : ramp=frames/2 : EndIf
 step=(frequency*4294967296)/rate
 ; The phase's high 16 bits form a reflected ramp. A short attack and
 ; release keep changes at the ends from producing an abrupt full-scale edge.
 For i=0 To frames-1
  wave=phase>>16
  If wave>32767 : wave=65535-wave : EndIf
  sample=(wave-16384)/4
  edge=i
  If edge>frames-1-i : edge=frames-1-i : EndIf
  If edge<ramp : sample=(sample*edge)/ramp : EndIf
  sample=sample&$FFFF
  zenToneSamples[first+i]=sample|(sample<<16)
  phase=(phase+step)&$FFFFFFFF
 Next
EndProcedure

Procedure.i ZentajiSoundPlay(*notes.ZentajiSoundNote,count.i)
 Protected rate.i,i.i,milliseconds.i,frames.i,nextFrame.i,total.i,*note.ZentajiSoundNote
 If *notes=0 Or count<1 Or count>#ZEN_TONE_MAX_NOTES : ProcedureReturn #ZEN_TONE_BAD : EndIf
 If (PeekQ(#ZEN_TONE_DEVICE)&$FFFF)<>12 : ProcedureReturn #ZEN_TONE_NO_DEVICE : EndIf
 rate=PeekQ(#ZEN_TONE_DEVICE+$58)
 If rate<8000 Or rate>#ZEN_TONE_MAX_RATE : ProcedureReturn #ZEN_TONE_NO_DEVICE : EndIf
 For i=0 To count-1
  *note=*notes+i*SizeOf(ZentajiSoundNote)
  If *note\milliseconds<1 Or *note\milliseconds>#ZEN_TONE_MAX_MS : ProcedureReturn #ZEN_TONE_BAD : EndIf
  If *note\frequency<>0 And (*note\frequency<20 Or *note\frequency>8000 Or *note\frequency>=rate/2)
   ProcedureReturn #ZEN_TONE_BAD
  EndIf
  milliseconds=milliseconds+*note\milliseconds
 Next
 If milliseconds>#ZEN_TONE_SEQUENCE_MS : ProcedureReturn #ZEN_TONE_BAD : EndIf
 If ZentajiSoundStop()=0 Or PeekQ(#ZEN_TONE_DEVICE+$10)<>0 Or PeekQ(#ZEN_TONE_DEVICE+$20)<>0 : ProcedureReturn #ZEN_TONE_BUSY : EndIf
 milliseconds=0
 For i=0 To count-1
  *note=*notes+i*SizeOf(ZentajiSoundNote)
  milliseconds=milliseconds+*note\milliseconds
  nextFrame=(rate*milliseconds)/1000
  ZentajiSoundRenderNote(frames,nextFrame-frames,rate,*note\frequency)
  frames=nextFrame
 Next
 total=frames+(rate*#ZEN_TONE_TAIL_MS)/1000
 For i=frames To total : zenToneSamples[i]=0 : Next
 ; A different owner can start the device while the buffer is being built.
 If PeekQ(#ZEN_TONE_DEVICE+$10)<>0 Or PeekQ(#ZEN_TONE_DEVICE+$20)<>0 : ProcedureReturn #ZEN_TONE_BUSY : EndIf
 zenToneOldAddress=PeekQ(#ZEN_TONE_DEVICE+$40)
 zenToneOldSize=PeekQ(#ZEN_TONE_DEVICE+$48)
 zenToneOldFormat=PeekQ(#ZEN_TONE_DEVICE+$50)
 zenToneOldWrite=PeekQ(#ZEN_TONE_DEVICE+$68)
 zenToneOldPeriod=PeekQ(#ZEN_TONE_DEVICE+$70)
 zenToneBytes=total*4 : zenToneEnd=frames*4
 PokeQ(#ZEN_TONE_DEVICE+$40,@zenToneSamples[0])
 PokeQ(#ZEN_TONE_DEVICE+$48,zenToneBytes+4)
 PokeQ(#ZEN_TONE_DEVICE+$50,0)
 PokeQ(#ZEN_TONE_DEVICE+$68,zenToneBytes)
 PokeQ(#ZEN_TONE_DEVICE+$70,0)
 PokeQ(#ZEN_TONE_DEVICE+$10,1)
 If PeekQ(#ZEN_TONE_DEVICE+$10)<>1
  ZentajiSoundRestore()
  ProcedureReturn #ZEN_TONE_REFUSED
 EndIf
 ProcedureReturn #ZEN_TONE_OK
EndProcedure

Procedure.i ZentajiSoundStart(frequency.i,milliseconds.i)
 Protected note.ZentajiSoundNote
 If frequency=0 : ProcedureReturn #ZEN_TONE_BAD : EndIf
 note\frequency=frequency : note\milliseconds=milliseconds
 ProcedureReturn ZentajiSoundPlay(@note,1)
EndProcedure
