XIncludeFile "Zentaji/Forge/file_abi.pbi"

Procedure.i ZfProgramFile(kind.i,path.i,pathBytes.i,buffer.i,bufferBytes.i,offset.i,count.i)
 Protected i.i,c.i,result.i,size.i
 Dim name.a[#ZFF_PATH_BYTES]
 If kind<#ZFF_SIZE Or kind>#ZFF_WRITE : ProcedureReturn #ZFF_BAD : EndIf
 If path=0 Or pathBytes<1 Or pathBytes>#ZFF_PATH_BYTES : ProcedureReturn #ZFF_BAD : EndIf
 If kind<>#ZFF_SIZE
  If buffer=0 Or bufferBytes<1 Or bufferBytes>#ZF_ARRAY_BYTES Or offset<0 Or count<0 Or count>bufferBytes
   ProcedureReturn #ZFF_BAD
  EndIf
 EndIf
 ; Copy the path before opening the file. The path may share the read buffer.
 For i=0 To pathBytes-1
  c=PeekA(path+i)
  If c=0 : Break : EndIf
  If c<32 Or c=127 : ProcedureReturn #ZFF_BAD : EndIf
  name[i]=c
 Next
 If i=0 Or i>=pathBytes : ProcedureReturn #ZFF_BAD : EndIf
 name[i]=0
 If HwStorageUp()=0 : ProcedureReturn #ZFF_NO_STORAGE : EndIf
 If kind=#ZFF_WRITE
  If SvcFileWriteAll(@name[0],buffer,count)<>1 : ProcedureReturn #ZFF_IO : EndIf
  ProcedureReturn count
 EndIf
 If SvcFileOpen(@name[0])<>1 : ProcedureReturn #ZFF_IO : EndIf
 size=SvcFileSize()
 result=size
 If kind=#ZFF_READ
  result=0
  If count>0 And offset<size
   If count>size-offset : count=size-offset : EndIf
   result=SvcFileReadAt(offset,buffer,count)
   If result<0 : result=#ZFF_IO : EndIf
  EndIf
 EndIf
 SvcFileClose()
 ProcedureReturn result
EndProcedure

CompilerIf Defined(ANVIL_BOARD_SEAM_LOOKUP,#PB_Constant)
Procedure.i ZfFileImageSpan(address.i,bytes.i)
 If address<gPmfLoad Or bytes<1 Or bytes>gPmfImgLen : ProcedureReturn 0 : EndIf
 ProcedureReturn Bool(address-gPmfLoad<=gPmfImgLen-bytes)
EndProcedure

Procedure.i ZfFilePayload(kind.i,path.i,pathBytes.i,buffer.i,bufferBytes.i,offset.i,count.i)
 If svcPayloadScope<>1 Or ZenCpuCoreId()<>0 : ProcedureReturn #ZFG_UNAVAILABLE : EndIf
 If ZfFileImageSpan(path,pathBytes)=0 : ProcedureReturn #ZFF_BAD : EndIf
 If kind<>#ZFF_SIZE And ZfFileImageSpan(buffer,bufferBytes)=0 : ProcedureReturn #ZFF_BAD : EndIf
 ProcedureReturn ZfProgramFile(kind,path,pathBytes,buffer,bufferBytes,offset,count)
EndProcedure
CompilerEndIf
