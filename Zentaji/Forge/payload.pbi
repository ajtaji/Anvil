; Wrap a caller-owned image whose payload already follows the header.
; Both editor output and guest-generated code use the same PMFBOOT ABI.
Procedure.i ZfPmfHeader(header.i,bytes.i,flags.i)
 Protected load.i=HwStageAddr(),stack.i,i.i
 If load=0 Or bytes<8 Or (bytes&7)<>0 : ProcedureReturn 0 : EndIf
 stack=((load+bytes+15)&-16)+HwPmfInitialStackBytes()
 If InPayload(load,stack-1)=0 : ProcedureReturn 0 : EndIf
 For i=0 To #PMF_HDR_LEN_V2-8 Step 8 : PokeQ(header+i,0) : Next
 PokeQ(header+#PMF_OFF_MAGIC,$00544F4F42464D50)
 PokeL(header+#PMF_OFF_VERSION,#PMF_VERSION_V2)
 PokeL(header+#PMF_OFF_HDRLEN,#PMF_HDR_LEN_V2)
 PokeQ(header+#PMF_OFF_LOAD,load) : PokeQ(header+#PMF_OFF_ENTRY,load)
 PokeQ(header+#PMF_OFF_IMGLEN,bytes) : PokeQ(header+#PMF_OFF_BSSBASE,load+bytes)
 PokeL(header+#PMF_OFF_FLAGS,flags)
 PokeL(header+#PMF_OFF_ARCH,#PMF_ARCH_ZENTAJI) : PokeL(header+#PMF_OFF_TARGET,#PMF_TARGET_ZENTAJI)
 PokeQ(header+#PMF_OFF_STACK,stack)
 Sha256Of(header+#PMF_HDR_LEN_V2,bytes,header+#PMF_OFF_SHA)
 ProcedureReturn #PMF_HDR_LEN_V2+bytes
EndProcedure

Procedure.i ZfHasPmfSuffix(path.i,bytes.i)
 If bytes<5 : ProcedureReturn 0 : EndIf
 path=path+bytes-4
 ProcedureReturn Bool(PeekA(path)=46 And ZfLower(PeekA(path+1))=112 And ZfLower(PeekA(path+2))=109 And ZfLower(PeekA(path+3))=102)
EndProcedure
