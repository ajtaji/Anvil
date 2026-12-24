; Native pixel-display owner. Requires memory.pbi, graphics_queue.pbi and the
; prompt timer owner. Images are permanently pinned inside the boot arena;
; page zero remains private to commands/fences. No pixel copy or CPU renderer.
; The producer must retire its GPU queue before presenting an image. A pending
; scanout is not reusable until Poll/Wait confirms the actual display latch.
; Foreign configuration quarantines this owner; never reset it to fake recovery.
XIncludeFile "Zentaji/Board/dma_transfer.pbi"
#ZEN_GFX_DISPLAY=$FFFF0000000C0000
Global zgdUp.i,zgdLost.i,zgdBase.i,zgdSpan.i,zgdPitch.i,zgdWidth.i,zgdHeight.i,zgdMode.i,zgdBuffers.i
Global zgdPending.i,zgdRequested.i,zgdShown.i,zgdEnabled.i,zgdSequence.q
Global zgdManaged.i,zgdWriter.i,zgdWriteIndex.i,zgdWriteDma.i,zgdWriteLaunches.i
Global zgdWriteToken.q,zgdWriteSerial.q
Global zgdCapacitySpan.i
; WHAT EACH PLANE STILL MISSES. The picture is 64 bands of equal height, one bit each. A plane gets only every
; second or third picture, so its mask collects the changes of the pictures it did not get, and a copy moves the
; bands of its own mask. The producer says which bands of its image changed since its last copy, just before it
; presents (ZentajiGraphicsDisplayChanged); a copy nobody described moves everything, and so does the first copy
; from another image or at another size.
Global Dim zgdMissing.q[3]
Global zgdChanged.q,zgdDescribed.i,zgdPartial.i,zgdLeft.q
Global zgdSource.i,zgdSourcePitch.i,zgdSourceWidth.i,zgdSourceHeight.i

Procedure.i ZentajiGraphicsDisplayOwned()
 Protected n.i,status.i
 If zgdUp=0 Or zgdLost<>0 : ProcedureReturn 0 : EndIf
 If ZenCpuStatus()<>0 Or ZenCpuCoreId()<>0 : ProcedureReturn 0 : EndIf
 If PeekQ(#ZEN_GFX_DISPLAY+$10)<>zgdEnabled Or PeekQ(#ZEN_GFX_DISPLAY+$20)<>0 Or PeekQ(#ZEN_GFX_DISPLAY+$40)<>zgdMode Or PeekQ(#ZEN_GFX_DISPLAY+$50)<>zgdWidth Or PeekQ(#ZEN_GFX_DISPLAY+$58)<>zgdHeight Or PeekQ(#ZEN_GFX_DISPLAY+$68)<>0 Or PeekQ(#ZEN_GFX_DISPLAY+$70)<>zgdPitch Or PeekQ($FFFF0000001A0040)<>0
  zgdLost=1 : ProcedureReturn 0
 EndIf
 For n=0 To zgdBuffers-1
  If PeekQ(#ZEN_GFX_DISPLAY+$78+n*8)<>zgdBase+n*zgdSpan : zgdLost=1 : ProcedureReturn 0 : EndIf
 Next
 status=PeekQ(#ZEN_GFX_DISPLAY+8)
 If (status&$FF00)<>0 Or (zgdPending=0 And ((status&1)<>0 Or PeekQ(#ZEN_GFX_DISPLAY+$90)<>zgdShown))
  zgdLost=1 : ProcedureReturn 0
 EndIf
 ProcedureReturn 1
EndProcedure

; Read-only geometry discovery shared with the Vulkan arena composition.
; Count comes from the native descriptor; duplicate or unsupported entries fail.
Procedure.i ZentajiGraphicsDisplayBufferCount()
 Protected table.i=$FFFF000000010000,total.i,entries.i,n.i,p.i,buffers.i
 If ZenCpuStatus()<>0 Or ZenCpuCoreId()<>0 : ProcedureReturn 0 : EndIf
 If PeekQ(table)<>$00494A41544E455A Or PeekU(table+8)<>1 Or PeekU(table+10)<>64 Or PeekL(table+20)<>64 : ProcedureReturn 0 : EndIf
 total=PeekL(table+12)&$FFFFFFFF : entries=PeekL(table+16)&$FFFFFFFF
 If total<64 Or total>65536 Or entries<1 Or entries>(total-64)/64 : ProcedureReturn 0 : EndIf
 For n=0 To entries-1
  p=table+64+n*64
  If PeekU(p)=13 And PeekA(p+2)=0 And PeekA(p+3)=1 And (PeekA(p+5)&1)<>0 And PeekQ(p+8)=#ZEN_GFX_DISPLAY And PeekQ(p+16)=65536
   If buffers<>0 : ProcedureReturn 0 : EndIf
   buffers=PeekQ(p+56)
   If buffers<2 Or buffers>3 : ProcedureReturn 0 : EndIf
  EndIf
 Next
 If buffers<2 Or buffers>3 : ProcedureReturn 0 : EndIf
 ProcedureReturn buffers
EndProcedure

Procedure.i ZentajiGraphicsDisplayStart(base.i)
 Protected w.i,h.i,pitch.i,span.i,n.i,last.i,buffers.i
 If zgdUp<>0 Or zgdLost<>0 Or zenMemoryGraphicsBase=0 Or ZenCpuStatus()<>0 Or ZenCpuCoreId()<>0 : ProcedureReturn 0 : EndIf
 If PeekQ(#ZEN_GFX_DISPLAY)<>$1000D Or PeekQ(#ZEN_GFX_DISPLAY+$10)<>0 Or PeekQ(#ZEN_GFX_DISPLAY+$20)<>0 Or PeekQ($FFFF0000001A0040)<>0 Or (PeekQ(#ZEN_GFX_DISPLAY+8)&$FF01)<>0 : ProcedureReturn 0 : EndIf
 buffers=ZentajiGraphicsDisplayBufferCount()
 If buffers=0 : ProcedureReturn 0 : EndIf
 w=PeekQ(#ZEN_GFX_DISPLAY+$50) : h=PeekQ(#ZEN_GFX_DISPLAY+$58)
 If w<1 Or w>16384 Or h<1 Or h>16384 : ProcedureReturn 0 : EndIf
 pitch=w*4 : span=(pitch*h+4095)&-4096
 If zgdCapacitySpan>span : span=zgdCapacitySpan : EndIf
 last=zenMemoryGraphicsBase+zenMemoryGraphicsBytes
 If base<zenMemoryGraphicsBase+4096 Or (base&4095)<>0 Or base>last Or span>(last-base)/buffers : ProcedureReturn 0 : EndIf
 zgdBuffers=buffers
 zgdBase=base : zgdSpan=span : zgdPitch=pitch : zgdWidth=w : zgdHeight=h
 zgdMode=PeekQ(#ZEN_GFX_DISPLAY+$40) : zgdShown=PeekQ(#ZEN_GFX_DISPLAY+$90)
 zgdEnabled=0 : zgdPending=0 : zgdSequence=0
 zgdManaged=0 : zgdWriter=0 : zgdWriteToken=0 : zgdWriteDma=0
 ZentajiGraphicsDisplayForget()
 PokeQ(#ZEN_GFX_DISPLAY+$68,0) : PokeQ(#ZEN_GFX_DISPLAY+$70,pitch)
 For n=0 To zgdBuffers-1 : PokeQ(#ZEN_GFX_DISPLAY+$78+n*8,base+n*span) : Next
 zgdUp=1
 ProcedureReturn ZentajiGraphicsDisplayOwned()
EndProcedure

; The bands that rows top to bottom-1 touch.
Procedure.q ZentajiGraphicsDisplayBands(top.i,bottom.i)
 Protected bands.q,n.i,height.i=(zgdHeight+63)/64
 If top<0 : top=0 : EndIf
 If bottom>zgdHeight : bottom=zgdHeight : EndIf
 If height<1 Or bottom<=top : ProcedureReturn 0 : EndIf
 For n=top/height To (bottom-1)/height : bands=bands|(1<<n) : Next
 ProcedureReturn bands
EndProcedure

; For the next copy only. Nothing else may have drawn in the image since its last copy.
Procedure ZentajiGraphicsDisplayChanged(bands.q)
 zgdChanged=bands : zgdDescribed=1
EndProcedure

; The image's address may come back with another picture in it: forget it.
Procedure ZentajiGraphicsDisplayForget()
 zgdSource=0 : zgdDescribed=0
EndProcedure

; Managed planes must be carved out of the Vulkan heap by the composition.
; Tokens distinguish an old writer from a later reuse of the same plane.
Procedure.i ZentajiGraphicsDisplayManagedStart(base.i)
 If ZentajiGraphicsDisplayStart(base)=0 : ProcedureReturn 0 : EndIf
 zgdManaged=1 : ProcedureReturn 1
EndProcedure

Procedure.q ZentajiGraphicsDisplayAcquireWrite()
 If zgdManaged=0 Or zgdWriter<>0 Or zgdPending<>0 Or ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn 0 : EndIf
 If zgdWriteSerial=$7FFFFFFFFFFFFFFF : ProcedureReturn 0 : EndIf
 zgdWriteIndex=0
 If zgdEnabled<>0 : zgdWriteIndex=(zgdShown+1)%zgdBuffers : EndIf
 zgdWriteSerial=zgdWriteSerial+1 : zgdWriteToken=zgdWriteSerial : zgdWriter=1
 zgdWriteDma=0 : ProcedureReturn zgdWriteToken
EndProcedure

Procedure.i ZentajiGraphicsDisplayWriteAddress(token.q)
 If token<1 Or token<>zgdWriteToken Or zgdWriter<>1 Or ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn 0 : EndIf
 ProcedureReturn zgdBase+zgdWriteIndex*zgdSpan
EndProcedure

Procedure.i ZentajiGraphicsDisplayWriteBegin(token.q,*dma.ZentajiDmaTransfer)
 If token<1 Or token<>zgdWriteToken Or zgdWriter<>1 Or ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn 0 : EndIf
 If *dma=0 : ProcedureReturn 0 : EndIf
 If *dma\state<>1 Or *dma\lost<>0 Or *dma\error<>0 Or ZentajiDmaOwned(*dma)=0 : ProcedureReturn 0 : EndIf
 zgdWriteDma=*dma : zgdWriteLaunches=*dma\launches : zgdWriter=2
 zgdPartial=0 : zgdMissing[zgdWriteIndex]=-1
 ProcedureReturn 1
EndProcedure

Procedure.i ZentajiGraphicsDisplayWriteRetire(token.q,*queue.ZentajiGraphicsQueue)
 Protected *dma.ZentajiDmaTransfer=zgdWriteDma
 If token<1 Or token<>zgdWriteToken Or zgdWriter<>2 Or ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn 0 : EndIf
 If *dma=0 Or *queue=0 : ProcedureReturn 0 : EndIf
 If *dma\state<>1 Or *dma\lost<>0 Or *dma\error<>0 Or ZentajiDmaOwned(*dma)=0 : ProcedureReturn 0 : EndIf
 If zgdPartial<>0
  ; CopyWrite saw each of its ranges retire.
  If zgdLeft<>0 : ProcedureReturn 0 : EndIf
 Else
  If *dma\launches<=zgdWriteLaunches : ProcedureReturn 0 : EndIf
  If *dma\copyBase<>zgdBase+zgdWriteIndex*zgdSpan Or *dma\copyBytes<>zgdPitch*zgdHeight : ProcedureReturn 0 : EndIf
 EndIf
 If *queue\state<>1 Or *queue\error<>0 Or *queue\sequence<1 Or ZentajiGraphicsOwned(*queue)=0 : ProcedureReturn 0 : EndIf
 If PeekQ(*queue\fence)<>*queue\sequence : ProcedureReturn 0 : EndIf
 zgdMissing[zgdWriteIndex]=0 : zgdWriter=3 : ProcedureReturn 1
EndProcedure

Procedure.i ZentajiGraphicsDisplayWriteAbort(token.q)
 If token<1 Or token<>zgdWriteToken Or zgdWriter<>1 Or ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn 0 : EndIf
 zgdWriter=0 : zgdWriteToken=0 : ProcedureReturn 1
EndProcedure

; A submitted write with uncertain retirement keeps its plane pinned forever.
Procedure.i ZentajiGraphicsDisplayWriteQuarantine(token.q)
 If ZenCpuStatus()<>0 Or ZenCpuCoreId()<>0 : ProcedureReturn 0 : EndIf
 If token<1 Or token<>zgdWriteToken Or zgdWriter<2 : ProcedureReturn 0 : EndIf
 zgdLost=1 : ProcedureReturn 1
EndProcedure

; Move the bands in zgdLeft, one range of neighbouring rows at a time, each proven retired.
Procedure.i zgdCopyBands(*dma.ZentajiDmaTransfer,source.i,sourcePitch.i,destination.i,deadline.i)
 Protected height.i=(zgdHeight+63)/64,n.i,band.i,top.i,rows.i,bands.q,now.i
 While n<64
  band=n : bands=0
  While n<64
   If (zgdLeft&(1<<n))=0 : Break : EndIf
   bands=bands|(1<<n) : n=n+1
  Wend
  If n=band : n=n+1 : Continue : EndIf
  top=band*height : rows=n*height
  If rows>zgdHeight : rows=zgdHeight : EndIf
  rows=rows-top
  If rows>0
   now=HwMicros()
   If now<0 Or now>=deadline : ProcedureReturn 0 : EndIf
   If ZentajiDmaRows(*dma,source+top*sourcePitch,sourcePitch,destination+top*zgdPitch,zgdPitch,zgdPitch,rows,0,deadline-now)=0 : ProcedureReturn 0 : EndIf
   If *dma\copyBase<>destination+top*zgdPitch Or *dma\copyBytes<>rows*zgdPitch : ProcedureReturn 0 : EndIf
  EndIf
  zgdLeft=zgdLeft&~bands
 Wend
 ProcedureReturn 1
EndProcedure

; The composition pins the source resource and holds its external GPU lease.
; Only native DMA writes the private plane. Every row must retire before ready.
Procedure.i ZentajiGraphicsDisplayCopyWrite(token.q,*dma.ZentajiDmaTransfer,source.i,sourcePitch.i,*queue.ZentajiGraphicsQueue,timeoutUs.i)
 Protected destination.i=ZentajiGraphicsDisplayWriteAddress(token),n.i,changed.q=-1,missing.q,started.i
 If destination=0 Or zgdWriter<>1 Or *dma=0 Or *queue=0 : ProcedureReturn 0 : EndIf
 If timeoutUs<1 Or timeoutUs>250000 Or HwPromptIdleReady()=0 : ProcedureReturn 0 : EndIf
 If *queue\state<>1 Or *queue\error<>0 Or *queue\sequence<1 Or ZentajiGraphicsOwned(*queue)=0 : ProcedureReturn 0 : EndIf
 If PeekQ(*queue\fence)<>*queue\sequence : ProcedureReturn 0 : EndIf
 If ZentajiDmaRowsValid(*dma,source,sourcePitch,destination,zgdPitch,zgdPitch,zgdHeight,0)=0 : ProcedureReturn 0 : EndIf
 If zgdDescribed<>0 And source=zgdSource And sourcePitch=zgdSourcePitch And zgdWidth=zgdSourceWidth And zgdHeight=zgdSourceHeight : changed=zgdChanged : EndIf
 For n=0 To zgdBuffers-1 : zgdMissing[n]=zgdMissing[n]|changed : Next
 zgdDescribed=0
 zgdSource=source : zgdSourcePitch=sourcePitch : zgdSourceWidth=zgdWidth : zgdSourceHeight=zgdHeight
 missing=zgdMissing[zgdWriteIndex]
 If ZentajiGraphicsDisplayWriteBegin(token,*dma)=0 : ProcedureReturn 0 : EndIf
 If missing<>-1
  started=HwMicros() : zgdPartial=1 : zgdLeft=missing
  If started<0 Or started>$7FFFFFFFFFFFFFFF-timeoutUs Or zgdCopyBands(*dma,source,sourcePitch,destination,started+timeoutUs)=0
   ZentajiGraphicsDisplayWriteQuarantine(token) : ProcedureReturn 0
  EndIf
 ElseIf ZentajiDmaRows(*dma,source,sourcePitch,destination,zgdPitch,zgdPitch,zgdHeight,0,timeoutUs)=0
  ZentajiGraphicsDisplayWriteQuarantine(token) : ProcedureReturn 0
 EndIf
 If ZentajiGraphicsDisplayWriteRetire(token,*queue)=0
  ZentajiGraphicsDisplayWriteQuarantine(token) : ProcedureReturn 0
 EndIf
 ProcedureReturn 1
EndProcedure

Procedure.i ZentajiGraphicsDisplayBlank()
 If zgdPending<>0 Or zgdWriter<>0 Or ZentajiGraphicsDisplayOwned()<>1 : ProcedureReturn 0 : EndIf
 PokeQ(#ZEN_GFX_DISPLAY+$10,0) : zgdEnabled=0
 ProcedureReturn ZentajiGraphicsDisplayOwned()
EndProcedure

Procedure.i ZentajiGraphicsDisplayPresent(*queue.ZentajiGraphicsQueue,index.i)
 If index<0 Or index>=zgdBuffers Or zgdPending<>0 Or ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn 0 : EndIf
 If zgdManaged<>0 And (zgdWriter<>3 Or index<>zgdWriteIndex) : ProcedureReturn 0 : EndIf
 If *queue=0 : ProcedureReturn 0 : EndIf
 If *queue\state<>1 Or *queue\error<>0 Or *queue\sequence<1 : ProcedureReturn 0 : EndIf
 If ZentajiGraphicsOwned(*queue)=0 Or PeekQ(*queue\fence)<>*queue\sequence : ProcedureReturn 0 : EndIf
 If zgdSequence=$7FFFFFFFFFFFFFFF : ProcedureReturn 0 : EndIf
 zgdRequested=index : zgdPending=1
 PokeQ(#ZEN_GFX_DISPLAY+$90,index)
 PokeQ(#ZEN_GFX_DISPLAY+$10,1) : zgdEnabled=1
 If zgdManaged<>0 : zgdWriter=0 : zgdWriteToken=0 : zgdWriteDma=0 : EndIf
 ProcedureReturn 1
EndProcedure

; 1 means the selected image has actually reached scanout, 0 still pending,
; -1 means ownership/error failure. A deadline never retires a pending image.
Procedure.i ZentajiGraphicsDisplayLatched()
 If ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn -1 : EndIf
 If zgdPending=0 : ProcedureReturn 1 : EndIf
 If (PeekQ(#ZEN_GFX_DISPLAY+8)&1)<>0 : ProcedureReturn 0 : EndIf
 If PeekQ(#ZEN_GFX_DISPLAY+$90)<>zgdRequested : zgdLost=1 : ProcedureReturn -1 : EndIf
 zgdShown=zgdRequested : zgdPending=0 : zgdSequence=zgdSequence+1
 ProcedureReturn 1
EndProcedure

; The producer's image was copied to its plane and is needed no longer, whenever the refresh comes. A producer that
; sets zgdSourceOnly gets that answer, 1 as soon as the plane is requested, and can draw its next picture meanwhile.
; It must see ZentajiGraphicsDisplayLatched() return 1 before it presents again. For everyone else this is the latch.
Global zgdSourceOnly.i
Procedure.i ZentajiGraphicsDisplayPoll()
 Protected status.i=ZentajiGraphicsDisplayLatched()
 If status=0 And zgdSourceOnly<>0 : ProcedureReturn 1 : EndIf
 ProcedureReturn status
EndProcedure

Procedure.i ZentajiGraphicsDisplayWait(microseconds.i)
 Protected start.q,now.q,result.i,n.i
 If microseconds<1 Or microseconds>250000 Or HwPromptIdleReady()=0 : ProcedureReturn 0 : EndIf
 start=HwMicros()
 If start<0 Or start>$7FFFFFFFFFFFFFFF-microseconds : ProcedureReturn 0 : EndIf
 For n=1 To 4096
  result=ZentajiGraphicsDisplayPoll()
  If result<>0 : ProcedureReturn Bool(result=1) : EndIf
  now=HwMicros()
  If now<start Or now-start>=microseconds Or HwPromptIdleReady()=0 : ProcedureReturn 0 : EndIf
  HwPromptIdleWait()
 Next
 ProcedureReturn 0
EndProcedure

Procedure.i ZentajiGraphicsDisplayRelease()
 Protected n.i
 If zgdPending<>0 Or zgdWriter<>0 Or ZentajiGraphicsDisplayOwned()=0 : ProcedureReturn 0 : EndIf
 PokeQ(#ZEN_GFX_DISPLAY+$10,0)
 For n=0 To zgdBuffers-1 : PokeQ(#ZEN_GFX_DISPLAY+$78+n*8,0) : Next
 PokeQ(#ZEN_GFX_DISPLAY+$70,0)
 zgdUp=0 : zgdEnabled=0
 ProcedureReturn 1
EndProcedure
