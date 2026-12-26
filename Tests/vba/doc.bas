Sub Letter()
    Dim p, n As Integer
    ActiveDocument.Content.InsertAfter "Dear reader" & vbCr & "The quick fox"
    For Each p In ActiveDocument.Paragraphs
        If InStr(p.Range.Text, "quick") > 0 Then p.Range.Font.Bold = True: p.Alignment = wdAlignParagraphCenter: n = n + 1
    Next p
    With ActiveDocument.Content.Find
        .Text = "fox": .Replacement.Text = "dog"
        .Execute Replace:=wdReplaceAll
    End With
    Selection.HomeKey Unit:=wdStory
    Selection.TypeText "Start: "
    ActiveDocument.Tables.Add Selection.Range, 2, 2
    ActiveDocument.Tables(ActiveDocument.Tables.Count).Cell(1, 2).Range.Text = "cell"
    Debug.Print n & " " & ActiveDocument.Paragraphs.Count
End Sub
