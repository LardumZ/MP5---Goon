# AAU report template — modernized local copy

Source: https://github.com/jkjaer/aauLatexTemplates
Folder: aauReportTemplate
Branch: master
Verified on: 19 October 2026
Repository commit: 74323cdaa6322e84463f0fd15f565b81b3fff042
Repository commit date: 2026-09-10T19:08:34Z
Last report-template commit: bd8638e5ae3e010d8721fca0dcf6c3dbeacdfefe
Last report-template change: 2020-09-02T09:25:07Z

The initial 28 upstream files were verified using SHA-256. The source has since
been modernized locally to address the warnings in the supplied Overleaf log.
The repository's BSD-3-Clause LICENSE is included. The unmodified original is
preserved in the separate aauReportTemplate-upstream.zip archive.

## Local changes (19 October 2026)

- Replace background/everypage with a one-page LaTeX shipout background hook.
- Use Biber instead of the BibTeX fallback, with an explicit .bib extension.
- Load csquotes for language-aware bibliography quotation handling.
- Remove inputenc: current LaTeX uses UTF-8 by default.
- Set pdfpagelabels when loading hyperref rather than afterwards.
- Give the two example covers distinct bookmarks and suppress their duplicate
  page anchors. Both cover alternatives remain available, as in upstream.
- Reserve 14 pt for running headers.
- Use minipages for the title-page columns to avoid stray space and box warnings.
- Shorten the example section heading so it fits the text width.
- Update the supplied Makefile to run Biber.

The document intentionally retains sample content and TODO notes. Replace these
when writing your report. To use only one cover, comment out the unwanted cover
input in master.tex. Modernization does not establish programme compliance.

## Start here

Open master.tex as the main document. Edit sections/frontpage.tex,
sections/frontpageImage.tex, sections/titlepages.tex, and sections/preface.tex
for your project details. Chapter files are in sections/. References are in
bib/mybib.bib; package settings are in setup/preamble.tex.

Upload this folder's contents to Overleaf and select master.tex with pdfLaTeX.
For a local TeX installation, run from this folder:

    pdflatex master.tex
    biber master
    pdflatex master.tex
    pdflatex master.tex

The updated template uses biblatex with Biber; Overleaf detects this automatically.
After replacing an existing Overleaf project's files, select master.tex as the
main document and use Recompile from scratch to discard old bibliography files.
The original, earlier custom starter remains separately in aau-project-template/.

## Validation

The updated source was compiled with Tectonic 0.17.0 (XeTeX, bundled LaTeX
2022) and matching Biber 2.17. The final 22-page PDF was produced successfully.
The final LaTeX log contains zero errors, warnings, overfull boxes, or underfull
boxes; Biber reports no warnings or errors. Covers, metadata pages, body, and
bibliography were rendered for visual review. The PDF uses the supplied sample
content. This is a local build check; a fresh Overleaf TeX Live 2026 run is still
needed after uploading the updated source files.
