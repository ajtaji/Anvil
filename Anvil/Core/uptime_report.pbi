; Shared machine-readable first line for hosts polling Anvil over a console.
Procedure AnvilReportUptime(secs.i, boots.i)
  ; The machine-readable line, first and alone.
  Print("uptime ")
  PrintDec(secs)
  Print(" boots ")
  If boots < 0
    Print("?")
  Else
    PrintDec(boots)
  EndIf
  PrintNl()

  ; Then the same thing for a person.
  Print("This monitor has been up for ")
  PrintDec(secs)
  PrintN(" seconds.")
  If boots >= 0
    Print("The board has started ")
    PrintDec(boots)
    PrintN(" times since the counter was last cleared.")
  Else
    PrintN("The boot counter is unavailable.")
  EndIf
  PrintN("Watch the first line: if the seconds ever go DOWN between two")
  PrintN("readings, the board reset in between - which is how a payload")
  PrintN("that wedged the machine is told apart from one that returned.")
EndProcedure
