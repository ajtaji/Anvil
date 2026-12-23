; Ordered native GPU lists over one permanently pinned command page.
; SPDX-License-Identifier: MIT
; Whole-list admission precedes any launch or command-page write. The portable
; engine owns immutable flight snapshots and retains ALL referenced resources
; until our final retirement. Coherent Zentaji RAM needs no cache-line flushes.
; One item's real GPU fence retires before we overwrite metadata for the next.

Procedure.i avkZenClearRectPreflight(*d.AnvilVkBackendDraw)
 If avkZenClientRange(*d,SizeOf(AnvilVkBackendDraw))=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If *d\loadColor<>0 And *d\loadColor<>1 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If avkZenTargetsPreflight(*d)<>#VK_SUCCESS : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 If *d\kind=#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT
  If *d\targetLayout\depth=0 Or *d\clearRectAspects<>#VK_IMAGE_ASPECT_DEPTH_BIT : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 ElseIf *d\kind<>#ANVIL_VK_RENDER_OP_CLEAR_RECT
  ProcedureReturn #ANVIL_VK_ERR_ARGS
 EndIf
 If *d\clearRectX<-$80000000 Or *d\clearRectX>$7FFFFFFF Or *d\clearRectY<-$80000000 Or *d\clearRectY>$7FFFFFFF : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If *d\clearRectW<0 Or *d\clearRectW>$FFFFFFFF Or *d\clearRectH<0 Or *d\clearRectH>$FFFFFFFF : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkZenListPreflight(*list.AnvilVkBackendDrawList)
 Protected n.i,bytes.i,rc.i,*first.AnvilVkBackendDraw,*d.AnvilVkBackendDraw
 If avkZenClientRange(*list,SizeOf(AnvilVkBackendDrawList))=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 If *list\drawCount<1 Or *list\drawCount>#ANVIL_VK_MAX_RECORDED_DRAWS : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 bytes=*list\drawCount*SizeOf(AnvilVkBackendDraw)
 If avkZenClientRange(*list\draws,bytes)=0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 *first=*list\draws
 If avkZenTargetsPreflight(*first)<>#VK_SUCCESS : ProcedureReturn #VK_ERROR_FEATURE_NOT_PRESENT : EndIf
 ; A GPU write must not corrupt a later flight record or nested snapshot.
 If avkZenTargetTouches(*first,*list,SizeOf(AnvilVkBackendDrawList))<>0 Or avkZenTargetTouches(*first,*list\draws,bytes)<>0 : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
 For n=0 To *list\drawCount-1
  *d=*list\draws+n*SizeOf(AnvilVkBackendDraw)
  If *d\targetBase<>*first\targetBase Or *d\targetBytes<>*first\targetBytes Or *d\width<>*first\width Or *d\height<>*first\height Or *d\pitch<>*first\pitch Or *d\clearBgra<>*first\clearBgra Or *d\loadColor<>*first\loadColor Or *d\targetLayout\depth<>*first\targetLayout\depth Or *d\targetLayout\nativeFormat<>*first\targetLayout\nativeFormat : ProcedureReturn #ANVIL_VK_ERR_ARGS : EndIf
  If *d\kind=#ANVIL_VK_RENDER_OP_DRAW
   rc=avkZenDrawPreflight(*d)
  ElseIf *d\kind=#ANVIL_VK_RENDER_OP_CLEAR_RECT Or *d\kind=#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT
   rc=avkZenClearRectPreflight(*d)
  Else
   rc=#ANVIL_VK_ERR_ARGS
  EndIf
  If rc<>#VK_SUCCESS : ProcedureReturn rc : EndIf
 Next
 ProcedureReturn #VK_SUCCESS
EndProcedure

Procedure.i avkZenSubmitRect(*d.AnvilVkBackendDraw,preserve.i)
 Protected rc.i,x.i,y.i,right.i,bottom.i
 rc=avkZenClearRectPreflight(*d)
 If rc<>#VK_SUCCESS : ProcedureReturn avkBackendRefuseBeforeLaunch(rc) : EndIf
 If avkZenLease<>#ANVIL_VK_GPU_LEASE_QUEUE Or avkZenPending<>0 Or avkZenQueue\state<>1 Or ZentajiGraphicsOwned(@avkZenQueue)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 If avkZenBeginItem(*d,preserve)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 x=*d\clearRectX : y=*d\clearRectY : right=x+*d\clearRectW : bottom=y+*d\clearRectH
 If x<0 : x=0 : EndIf : If y<0 : y=0 : EndIf
 If right>*d\width : right=*d\width : EndIf : If bottom>*d\height : bottom=*d\height : EndIf
 If right<x : right=x : EndIf : If bottom<y : bottom=y : EndIf
 avkZenBlankCommand() : avkZenCommand[0]=4
 PokeL(@avkZenCommand[0]+8,x) : PokeL(@avkZenCommand[0]+12,y)
 PokeL(@avkZenCommand[0]+16,right) : PokeL(@avkZenCommand[0]+20,bottom)
 If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 avkZenBlankCommand()
 If *d\kind=#ANVIL_VK_RENDER_OP_CLEAR_DEPTH_RECT
  avkZenCommand[0]=$205 : PokeL(@avkZenCommand[0]+12,*d\clearRectBgra)
 Else
  avkZenCommand[0]=$105 : PokeL(@avkZenCommand[0]+8,*d\clearRectBgra)
 EndIf
 If avkZenAppendCommand()=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 If ZentajiGraphicsSubmit(@avkZenQueue)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 avkZenPending=1 : avkZenNativeError=0
 ProcedureReturn #ANVIL_VK_JOB_PENDING
EndProcedure

Procedure.i avkZenListKick()
 Protected *d.AnvilVkBackendDraw
 *d=avkZenListBase+avkZenListIndex*SizeOf(AnvilVkBackendDraw)
 If *d\kind<>#ANVIL_VK_RENDER_OP_DRAW : ProcedureReturn avkZenSubmitRect(*d,Bool(avkZenListIndex<>0)) : EndIf
 ProcedureReturn avkZenSubmitOne(*d,Bool(avkZenListIndex<>0))
EndProcedure

Procedure.i avkBackendSubmitDraw(*list.AnvilVkBackendDrawList)
 Protected rc.i
 If avkZenClientRange(*list,SizeOf(AnvilVkBackendDrawList))=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#ANVIL_VK_ERR_ARGS) : EndIf
 If *list\validateOnly<>0
  ; Asked before the queue owns the GPU: would this list be accepted?
  rc=avkZenListPreflight(*list)
  If rc<>#VK_SUCCESS : ProcedureReturn avkBackendRefuseBeforeLaunch(rc) : EndIf
  ProcedureReturn #ANVIL_VK_JOB_DONE
 EndIf
 If avkZenListActive<>0 Or avkZenPending<>0 Or avkZenLease<>#ANVIL_VK_GPU_LEASE_QUEUE Or avkZenQueue\state<>1 Or ZentajiGraphicsOwned(@avkZenQueue)=0 : ProcedureReturn avkBackendRefuseBeforeLaunch(#VK_ERROR_DEVICE_LOST) : EndIf
 rc=avkZenListPreflight(*list)
 If rc<>#VK_SUCCESS : ProcedureReturn avkBackendRefuseBeforeLaunch(rc) : EndIf
 avkZenListBase=*list\draws : avkZenListCount=*list\drawCount : avkZenListIndex=0
 rc=avkZenListKick()
 If rc=#ANVIL_VK_JOB_PENDING
  avkZenListActive=1
 Else
  avkZenListBase=0 : avkZenListCount=0
 EndIf
 ProcedureReturn rc
EndProcedure

Procedure.i avkBackendPoll()
 Protected rc.i
 If avkZenListActive<0 : ProcedureReturn -1 : EndIf
 rc=avkZenPollOne()
 If rc<0
  If avkZenListActive<>0 : avkZenListActive=-1 : EndIf
  ProcedureReturn -1
 EndIf
 If rc=0 : ProcedureReturn 0 : EndIf
 If avkZenListActive=0 : ProcedureReturn 1 : EndIf
 avkZenListIndex=avkZenListIndex+1
 If avkZenListIndex=avkZenListCount
  avkZenListActive=0 : avkZenListBase=0 : avkZenListCount=0
  ProcedureReturn 1
 EndIf
 rc=avkZenListKick()
 If rc<>#ANVIL_VK_JOB_PENDING
  ; Earlier items have launched. This is never a retryable no-launch refusal.
  ; The portable flight will quarantine the lease and all retained resources.
  avkZenNativeError=avkBackendRefusalCode : avkZenListActive=-1
  ProcedureReturn -1
 EndIf
 ProcedureReturn 0
EndProcedure
