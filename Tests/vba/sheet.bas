Option Explicit
Private Type Person
    Name As String
    Age As Integer
End Type
Enum Level
    Low = 1
    High
End Enum
Const Tax As Double = 0.2
Dim calls As Long

Sub Everything()
    Dim i As Integer, total As Double, s As String, a(1 To 3) As Long, p As Person, c As New Collection, d As Object, v
    For i = 1 To 5: Cells(i, 1).Value = i * i: Next i
    Range("B1:B5").Formula = "=A1*2"
    total = Application.WorksheetFunction.Sum(Range("A1:A5"))
    Range("D1") = total
    With Range("D1").Font
        .Bold = True: .Size = 14
        .Color = RGB(255, 0, 0)
    End With
    Range("D2").Value = Fact(5)
    a(2) = 7: ReDimTest s
    Range("D3").Value = s
    p.Name = "Ann": p.Age = 30
    Range("D4").Value = p.Name & " is " & p.Age
    c.Add "x", "k": c.Add "y"
    For Each v In c
        s = s & v
    Next
    Range("D5").Value = s & c("k") & c.Count
    Set d = CreateObject("Scripting.Dictionary")
    d("one") = 1: d("two") = d("one") + 1
    Range("D6").Value = d("two") + High
    Select Case total
        Case Is < 10, 11: Range("D7").Value = "small"
        Case 12 To 60: Range("D7").Value = "medium"
        Case Else: Range("D7").Value = "large"
    End Select
    On Error Resume Next
    i = 1 / 0
    Range("D8").Value = Err.Number
    On Error GoTo Trouble
    Err.Clear
    i = CInt("abc")
    Range("D9").Value = "not reached"
    GoTo Done
Trouble:
    Range("D9").Value = "caught " & Err.Number
    Resume Done
Done:
    On Error GoTo 0
    Range("D10").Value = Range("A" & Rows.Count).End(xlUp).Row
    Range("D11").Value = Format(1234.5, "#,##0.00") & "|" & Format(DateSerial(2026, 12, 25), "yyyy-mm-dd") & "|" & Format(0.256, "0.0%")
    Dim n As Long: n = 5
    Change n
    Range("D12").Value = n
    Do While n > 0
        n = n - 4
        If n < 3 Then Exit Do
    Loop
    Range("D13").Value = n
    Range("D14").Value = Split("a,b,c", ",")(1) & UBound(Split("a,b,c", ",")) & Left("hello", 2) & Mid("hello", 2, 3) & InStr("hello", "l") & Replace("aXbX", "X", "-")
    Range("D15").Value = CBool(3 > 2 And Not (1 = 2)) & (7 \ 2) & (7 Mod 4) & (2 ^ 3)
    If total = 55 Then Range("D16").Value = "yes" Else Range("D16").Value = "no"
    Range("F1:G2").Value = Range("A1:B2").Value
    Range("A1:A5").Interior.Color = vbYellow
    Worksheets.Add.Name = "Made"
    Worksheets("Made").Range("A1").Value = Tax * 100
    Debug.Print "done"; calls
End Sub
Function Fact(ByVal n As Long) As Long
    calls = calls + 1
    If n <= 1 Then
        Fact = 1
    Else
        Fact = n * Fact(n - 1)
    End If
End Function
Private Sub ReDimTest(ByRef out As String)
    Dim x() As String, i As Integer
    ReDim x(0 To 1): x(0) = "p": x(1) = "q"
    ReDim Preserve x(0 To 2): x(2) = "r"
    For i = LBound(x) To UBound(x)
        out = out & x(i)
    Next i
End Sub
Sub Change(n As Long)
    n = n * 2
End Sub
Sub Forbidden()
    Shell "ls"
End Sub
Sub Endless()
    Do
    Loop
End Sub
