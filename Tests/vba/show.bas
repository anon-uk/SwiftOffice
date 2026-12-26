Sub Deck()
    Dim s As Slide, b As Shape, i As Integer
    Set s = ActivePresentation.Slides.Add(ActivePresentation.Slides.Count + 1, ppLayoutBlank)
    Set b = s.Shapes.AddShape(msoShapeOval, 50, 60, 200, 100)
    b.Name = "Ball": b.TextFrame.TextRange.Text = "Hello" & vbCr & "there"
    b.Fill.ForeColor.RGB = RGB(0, 128, 0)
    b.TextFrame.TextRange.Font.Size = 28
    For i = 1 To ActivePresentation.Slides.Count
        Debug.Print i; ActivePresentation.Slides(i).Shapes.Count
    Next
    Debug.Print s.Shapes("Ball").Left; b.TextFrame.TextRange.Text
End Sub
