; Several command buffers in one submission, the older path's part (vk_sizes.pbi):
; what waiting ones hold, and the layouts their images go through.
; SPDX-License-Identifier: MIT

CompilerIf #ANVIL_VK_GENERAL = 0

Procedure avkOlderMemberRefs(c.i, delta.i)
  Define i.i, img.i, mem.i, fb.i, rp.i, draw.i, op.i
  For i=0 To avkCbRefCount[c]-1
    img=avkRefSlot[avkRefIndex(c,i)] : mem=avkImgMemSlot[img]
    avkImgInFlight[img]=avkImgInFlight[img]+delta
    avkMemInFlight[mem]=avkMemInFlight[mem]+delta
  Next
  draw=avkCbDrawHead[c]
  While draw
    Define p.i=avkPipeSlot(avkRecordedDraw[draw]\pipeline),uniformSet.i=0,sampleSet.i=0
    If p
      avkPipeInFlight[p]=avkPipeInFlight[p]+delta
      If avkPipeUsesUniform[p]
        uniformSet=avkRecordedGraphicsSet(draw,avkPipeUniformSet[p])
        avkBatchDescriptorRefs(uniformSet,delta)
      EndIf
      If avkPipeUsesSample[p]
        sampleSet=avkRecordedGraphicsSet(draw,avkPipeSampleSet[p])
        If sampleSet<>uniformSet : avkBatchDescriptorRefs(sampleSet,delta) : EndIf
      EndIf
    EndIf
    avkBatchBufferRefs(avkRecordedDraw[draw]\indirectBuffer,delta)
    avkBatchBufferRefs(avkRecordedDraw[draw]\indexBuffer,delta)
    For i=0 To #ANVIL_VK_MAX_BINDINGS-1
      avkBatchBufferRefs(avkRecordedDraw[draw]\vertexBuffer[i],delta)
    Next
    draw=avkRecordedDraw[draw]\next
  Wend
  op=avkCbOpHead[c]
  While op
    If avkOpKind[op]=#ANVIL_VK_OP_DRAW_PASS Or avkOpKind[op]=#ANVIL_VK_OP_RENDER_CLEAR
      fb=avkFbSlot(avkRecordedPass[op]\framebuffer) : rp=avkRpSlot(avkRecordedPass[op]\renderPass)
      avkFbInFlight[fb]=avkFbInFlight[fb]+delta
      avkRpInFlight[rp]=avkRpInFlight[rp]+delta
      If avkRpSignature[rp]\colorTargetCount>1
        For i=0 To avkFbColorViews[fb]\count-1
          avkBatchViewRefs(avkFbColorViews[fb]\view[i],delta)
        Next
      Else
        avkBatchViewRefs(avkFbViewHandle[fb],delta)
        avkBatchViewRefs(avkFbDepthView[fb],delta)
      EndIf
    EndIf
    op=avkOpNext[op]
  Wend
EndProcedure

; The layouts all images are in now. While the command buffers are checked, these
; follow what each would leave behind.
Procedure avkOlderBatchLayouts()
  Define i.i,layer.i,level.i,index.i
  For i=1 To #ANVIL_VK_MAX_IMAGES
    If avkImgLive[i]
      For level=0 To avkImgLevels[i]-1
        For layer=0 To avkImgLayers[i]-1
          index=avkSubresourceIndex(i,layer,level) : avkBatchLayouts[index]=avkImgLayout[index]
        Next
      Next
    EndIf
  Next
EndProcedure
Procedure avkOlderBatchFollow(c.i)
  Define k.i,img.i,layout.i
  For k=0 To avkCbRefCount[c]-1
    img=avkRefSlot[avkRefIndex(c,k)] : layout=avkRefCur[avkRefIndex(c,k)]
    If layout<>#ANVIL_VK_LAYOUT_UNKNOWN : avkBatchLayouts[avkSubresourceIndex(img,avkRefLayer[avkRefIndex(c,k)],avkRefMip[avkRefIndex(c,k)])]=layout : EndIf
  Next
EndProcedure

; Are the images of a recording still the ones it was made with?
Procedure.i avkOlderImagesLive(c.i)
  Define j.i,s.i
  For j=0 To avkCbRefCount[c]-1
    s=avkImgSlot(avkRefImage[avkRefIndex(c,j)])
    If s=0 Or s<>avkRefSlot[avkRefIndex(c,j)] Or avkImgBound[s]=0 : ProcedureReturn 0 : EndIf
  Next
  ProcedureReturn 1
EndProcedure

CompilerEndIf
