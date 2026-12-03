; Sprite commands use Anvil storage, the shared PNG decoder and the board's
; existing Vulkan sprite owner. Decode scratch never backs a queued draw.
XIncludeFile "Anvil/Graphics/neon_png_decode.pbi"
#ZFG_SPRITE_FILE_BYTES=131072
#ZFG_SPRITE_WORK_BYTES=#ZFG_SPRITE_FILE_BYTES+3*#ZFG_SPRITE_BYTES+12288
Global Dim zfgEncoded.q[#ZFG_SPRITE_FILE_BYTES/8]
Global Dim zfgWork.q[#ZFG_SPRITE_WORK_BYTES/8]
Global Dim zfgCandidate.q[#ZFG_SPRITE_BYTES/8]

Procedure ZfSpriteLoad(slot.i)
 Protected pathBytes.i,bytes.i,got.i,i.i,destination.i,image.NeonSpriteAssetInfo
 pathBytes=ParseStoragePath()
 SkipSpace()
 If pathBytes<1 Or gLine[gPos]<>0
  PrintN("!! Forge sprite load expects a slot and one storage path.")
  ProcedureReturn
 EndIf
 If ZentajiForgeSpriteReferenced(slot)<>0
  PrintN("!! The canvas still uses this sprite. Clear the drawing before replacing it.")
  ProcedureReturn
 EndIf
 If HwStorageUp()=0 : ProcedureReturn : EndIf
 If HwFileOpen(@gName[0])=0 : ZfStorageError() : ProcedureReturn : EndIf
 bytes=HwFileSize()
 If bytes<1 Or bytes>#ZFG_SPRITE_FILE_BYTES
  HwFileClose()
  PrintN("!! Forge sprite files must be nonempty PNGs up to 128 KiB.")
  ProcedureReturn
 EndIf
 got=HwFileReadAt(0,@zfgEncoded[0],bytes)
 If got<>bytes : ZfStorageError() : HwFileClose() : ProcedureReturn : EndIf
 HwFileClose()
 If NeonPngDecode(@image,@zfgEncoded[0],bytes,@zfgCandidate[0],#ZFG_SPRITE_BYTES,-1,0,0,@zfgWork[0],#ZFG_SPRITE_WORK_BYTES)<>0
  PrintN("!! Forge could not decode the sprite. Check the PNG and its size.")
  ProcedureReturn
 EndIf
 If image\width>#ZFG_SPRITE_DIM Or image\height>#ZFG_SPRITE_DIM
  PrintN("!! Forge sprites accept up to 128 pixels on each side.")
  ProcedureReturn
 EndIf
 If zngDrainFrame()<>1 Or ZentajiForgeSpriteUpload(slot,@zfgCandidate[0],image\width,image\height)<>0
  PrintN("!! Forge could not upload the sprite to Vulkan.")
  ProcedureReturn
 EndIf
 destination=ZentajiForgeSpritePixels(slot)
 For i=0 To image\width*image\height*4-4 Step 4
  PokeL(destination+i,PeekL(@zfgCandidate[0]+i))
 Next
 zfgSprites[slot]\width=image\width : zfgSprites[slot]\height=image\height
 Print("Forge sprite ") : PrintDec(slot+1) : PrintN(" loaded")
EndProcedure

Procedure ZfSpriteUnload(slot.i)
 If gLine[gPos]<>0
  PrintN("!! Forge sprite unload expects exactly one slot.")
 ElseIf ZentajiForgeSpriteReferenced(slot)<>0
  PrintN("!! The canvas still uses this sprite. Clear the drawing before unloading it.")
 ElseIf zfgSprites[slot]\width>0
  If zngDrainFrame()<>1 Or NeonVkPortSpriteClear(@zfgSprites[slot]\texture)<>0
   PrintN("!! Forge could not release the Vulkan sprite.")
   ProcedureReturn
  EndIf
  zfgSprites[slot]\width=0 : zfgSprites[slot]\height=0
  Print("Forge sprite ") : PrintDec(slot+1) : PrintN(" unloaded")
 EndIf
EndProcedure

Procedure.i ZfSpritePlace(slot.i)
 Protected n.i,value.i
 Dim fields.i[4]
 If zfgSprites[slot]\width=0 : PrintN("!! Load a PNG into that Forge sprite slot first.") : ProcedureReturn 1 : EndIf
 While gLine[gPos]<>0 And n<4
  value=ParseDec()
  If gParseOk=0 Or value<0 : ProcedureReturn 0 : EndIf
  If gLine[gPos]<>0 And gLine[gPos]<>32 And gLine[gPos]<>9 : ProcedureReturn 0 : EndIf
  fields[n]=value : n=n+1
  SkipSpace()
 Wend
 If gLine[gPos]<>0 Or (n<>2 And n<>4) : ProcedureReturn 0 : EndIf
 If fields[0]>=#ZFG_WIDTH Or fields[1]>=#ZFG_HEIGHT : ProcedureReturn 0 : EndIf
 If n=2 : fields[2]=zfgSprites[slot]\width : fields[3]=zfgSprites[slot]\height : EndIf
 If fields[2]<1 Or fields[2]>#ZFG_WIDTH Or fields[3]<1 Or fields[3]>#ZFG_HEIGHT : ProcedureReturn 0 : EndIf
 If ZentajiForgeCanvasAdd(#ZFG_SPRITE,fields[0],fields[1],fields[2],fields[3],slot)=0
  PrintN("!! The Forge canvas holds 128 shapes. Clear it or fill the whole canvas.")
 EndIf
 ProcedureReturn 1
EndProcedure

Procedure ZfSprite()
 Protected start.i=gPos,slot.i,load.i,unload.i
 If zngUp=0 Or zngFault<>0
  PrintN("!! Forge sprites need the native Vulkan console.")
  ProcedureReturn
 EndIf
 gWordAt=start
 While gLine[gPos]<>0 And gLine[gPos]<>32 And gLine[gPos]<>9 : gPos=gPos+1 : Wend
 gWordLen=gPos-start
 load=WordIs("load") : unload=WordIs("unload")
 If load=0 And unload=0 : gPos=start : EndIf
 slot=ParseDec()
 If gParseOk=0 Or slot<1 Or slot>#ZFG_SPRITE_SLOTS Or (gLine[gPos]<>0 And gLine[gPos]<>32 And gLine[gPos]<>9)
  PrintN("!! Forge sprite expects a slot from 1 to 4. Type help for syntax.")
  ProcedureReturn
 EndIf
 SkipSpace()
 If load<>0
  ZfSpriteLoad(slot-1)
 ElseIf unload<>0
  ZfSpriteUnload(slot-1)
 ElseIf ZfSpritePlace(slot-1)=0
  PrintN("!! Forge sprite expects a canvas point and optional positive width and height.")
 EndIf
EndProcedure
