; Encode a scalar R instruction with the shared Zentaji opcode fields.
Procedure.q ZfAlu(op.q,rd.q,ra.q,rb.q)
 ProcedureReturn ZfEmit(op|(rd<<8)|(ra<<16)|(rb<<24))
EndProcedure
