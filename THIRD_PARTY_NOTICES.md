# Third-party notices

LingoFuse-rAgent is MIT-licensed. It vendors the LingoFuse R package binding
under `vendor/lingofuse` from the LingoFuse project:

- LingoFuse R binding (`lingofuse` 0.5.0) — MIT License, Copyright (c) PassByYou888 and contributors
  - Source: https://github.com/PassByYou888/LingoFuse

Build-time tools (not vendored in this repository):

- R — GNU General Public License 2 or 3
  - Source: https://www.r-project.org/
- Rtools (Windows C/C++ build toolchain) — GPL and component licenses
  - Source: https://cran.r-project.org/bin/windows/Rtools/

The client code uses only base R. JSON encoding and decoding are implemented in
`R/json.R`; there are no jsonlite, testthat or other third-party R package
dependencies.