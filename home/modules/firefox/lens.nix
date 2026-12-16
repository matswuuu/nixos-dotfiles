{
  # Chrome-style "Search with Google Lens" (drag over any area, PDFs included).
  # Privileged autoconfig code, because extensions can't touch the PDF viewer.
  firefox.extraPrefs = builtins.readFile ./lens.js;
}
