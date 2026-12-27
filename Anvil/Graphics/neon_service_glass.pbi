; SPDX-License-Identifier: MIT
; The program's side of glass that blurs what is behind it, and of pictures that are kept
; (Anvil/Hal/neon_service_api.pbi says what each request does). After neon_service_client.pbi.
; Ask NeonServiceOffers(#NEON_SERVICE_GLASS) and NeonServiceOffers(#NEON_SERVICE_PICTURES) first.
Procedure.i NeonServiceGlassBegin(width.i,height.i,scale.i,r.f,g.f,b.f)
  Protected request.NeonServiceGlassBeginRequest,rc.i
  If nscCallBusy<>0 : ProcedureReturn nscFail(#NEON_SERVICE_ERR_BUSY) : EndIf
  If nscReady=0 Or (nscFrame<>0 And nscFrame<>3) : ProcedureReturn nscFail(#NEON_SERVICE_ERR_STATE) : EndIf
  request\width=width : request\height=height : request\scale=scale : request\r=r : request\g=g : request\b=b
  rc=NeonServiceRequestExtension(#NEON_SERVICE_GLASS_BEGIN,@request,SizeOf(NeonServiceGlassBeginRequest),-1,#NEON_SERVICE_GLASS,#NEON_SERVICE_GLASS_MINOR,1)
  If rc=0 : nscFrame=1 : EndIf
  ProcedureReturn rc
EndProcedure
; What lies behind the glass has been drawn. Next: NeonServiceGlassBlur, another NeonServiceGlassBegin, or NeonServiceBegin.
Procedure.i NeonServiceGlassEnd()
  Protected rc.i
  rc=NeonServiceRequestExtension(#NEON_SERVICE_GLASS_END,0,0,1,#NEON_SERVICE_GLASS,#NEON_SERVICE_GLASS_MINOR,1)
  If rc=0 : nscFrame=3 : EndIf
  ProcedureReturn rc
EndProcedure
Procedure.i NeonServiceGlassBlur(slot.i,x.i,y.i,w.i,h.i,work.i,sigma.f)
  Protected request.NeonServiceGlassBlurRequest
  If nscFrame<>3 : ProcedureReturn nscFail(#NEON_SERVICE_ERR_STATE) : EndIf
  request\slot=slot : request\x=x : request\y=y : request\w=w : request\h=h : request\work=work : request\sigma=sigma
  ProcedureReturn NeonServiceRequestExtension(#NEON_SERVICE_GLASS_BLUR,@request,SizeOf(NeonServiceGlassBlurRequest),-1,#NEON_SERVICE_GLASS,#NEON_SERVICE_GLASS_MINOR,1)
EndProcedure
; *shape: the 32 numbers of a shape.
Procedure.i NeonServiceGlassDraw(slot.i,*shape,x.f,y.f,w.f,h.f,canvasW.f,canvasH.f)
  Protected request.NeonServiceGlassDrawRequest,k.i
  If *shape=0 : ProcedureReturn nscFail(#NEON_SERVICE_ERR_ARGS) : EndIf
  request\slot=slot : request\x=x : request\y=y : request\w=w : request\h=h : request\canvasW=canvasW : request\canvasH=canvasH
  For k=0 To 31 : PokeL(@request\shape[0]+k*4,PeekL(*shape+k*4)) : Next
  ProcedureReturn NeonServiceRequestExtension(#NEON_SERVICE_GLASS_DRAW,@request,SizeOf(NeonServiceGlassDrawRequest),1,#NEON_SERVICE_GLASS,#NEON_SERVICE_GLASS_MINOR,0)
EndProcedure
; The number of the picture, or 0 (NeonServiceError says why).
Procedure.i NeonServicePictureLoad(*pixels,width.i,height.i,bgra.i)
  Protected request.NeonServicePictureLoadRequest,handle.i
  If *pixels=0 Or width<1 Or height<1 Or width>#NEON_SERVICE_MAX_PICTURE_DIM Or height>#NEON_SERVICE_MAX_PICTURE_DIM : nscFail(#NEON_SERVICE_ERR_ARGS) : ProcedureReturn 0 : EndIf
  request\pixels=*pixels : request\sourceBytes=width*height*4 : request\width=width : request\height=height : request\bgra=bgra
  handle=NeonServiceRequestExtension(#NEON_SERVICE_PICTURE_LOAD,@request,SizeOf(NeonServicePictureLoadRequest),0,#NEON_SERVICE_PICTURES,#NEON_SERVICE_GLASS_MINOR,0)
  If handle<0 : ProcedureReturn 0 : EndIf
  If handle=0 : nscFail(#NEON_SERVICE_ERR_PROVIDER) : EndIf
  ProcedureReturn handle
EndProcedure
Procedure.i NeonServicePictureFree(handle.i)
  Protected request.NeonServiceSpriteHandleRequest
  request\handle=handle
  ProcedureReturn NeonServiceRequestExtension(#NEON_SERVICE_PICTURE_FREE,@request,SizeOf(NeonServiceSpriteHandleRequest),0,#NEON_SERVICE_PICTURES,#NEON_SERVICE_GLASS_MINOR,0)
EndProcedure
Procedure.i NeonServicePictureDraw(handle.i,*shape,canvasW.f,canvasH.f)
  Protected request.NeonServicePictureDrawRequest,k.i
  If *shape=0 : ProcedureReturn nscFail(#NEON_SERVICE_ERR_ARGS) : EndIf
  request\handle=handle : request\canvasW=canvasW : request\canvasH=canvasH
  For k=0 To 31 : PokeL(@request\shape[0]+k*4,PeekL(*shape+k*4)) : Next
  ProcedureReturn NeonServiceRequestExtension(#NEON_SERVICE_PICTURE_DRAW,@request,SizeOf(NeonServicePictureDrawRequest),1,#NEON_SERVICE_PICTURES,#NEON_SERVICE_GLASS_MINOR,0)
EndProcedure
; What the glass came to. 0, or why there is no answer.
Procedure.i NeonServiceGlassCounts(*info.NeonServiceGlassInfo)
  ProcedureReturn NeonServiceRequestExtension(#NEON_SERVICE_GLASS_INFO,*info,SizeOf(NeonServiceGlassInfo),-1,#NEON_SERVICE_GLASS,#NEON_SERVICE_GLASS_MINOR,0)
EndProcedure
