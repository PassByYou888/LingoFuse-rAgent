# Base-R JSON codec for the Z-AgentHub R client (no third-party dependencies).

zh_object <- function(...) {
  dots <- list(...)
  if (length(dots) == 0L) {
    return(structure(list(), class = c("zh_json_object", "list")))
  }
  nms <- names(dots)
  if (is.null(nms) || any(!nzchar(nms))) {
    stop("zh_object: all fields must be named")
  }
  structure(dots, class = c("zh_json_object", "list"))
}

zh_array <- function(...) {
  structure(list(...), class = c("zh_json_array", "list"))
}

zh_is_object <- function(x) {
  if (!is.list(x)) return(FALSE)
  if (inherits(x, "zh_json_object")) return(TRUE)
  if (inherits(x, "zh_json_array")) return(FALSE)
  nms <- names(x)
  !is.null(nms) && length(nms) > 0L
}

zh_is_array <- function(x) {
  is.list(x) && !zh_is_object(x)
}

.zh_json_escape <- function(s) {
  s <- enc2utf8(as.character(s)[1L])
  bytes <- as.integer(charToRaw(s))
  out <- integer(0)
  for (b in bytes) {
    if (b == 34L) {
      out <- c(out, 92L, 34L)
    } else if (b == 92L) {
      out <- c(out, 92L, 92L)
    } else if (b == 8L) {
      out <- c(out, 92L, 98L)
    } else if (b == 9L) {
      out <- c(out, 92L, 116L)
    } else if (b == 10L) {
      out <- c(out, 92L, 110L)
    } else if (b == 12L) {
      out <- c(out, 92L, 102L)
    } else if (b == 13L) {
      out <- c(out, 92L, 114L)
    } else if (b < 32L) {
      hex <- sprintf("%04x", b)
      out <- c(out, 92L, 117L, as.integer(charToRaw(hex)))
    } else {
      out <- c(out, b)
    }
  }
  rawToChar(as.raw(out))
}

.zh_encode_number <- function(x) {
  if (length(x) != 1L || is.na(x) || !is.finite(x)) return("null")
  if (is.integer(x)) return(as.character(x))
  if (x == trunc(x) && abs(x) < 1e15) {
    return(sprintf("%.0f", x))
  }
  trimws(format(x, digits = 15, scientific = FALSE, trim = TRUE))
}

zh_to_json <- function(x) {
  if (is.null(x)) return("null")
  if (is.logical(x)) {
    if (length(x) != 1L) stop("zh_to_json: logical value must be length 1")
    if (is.na(x)) return("null")
    return(if (x) "true" else "false")
  }
  if (is.numeric(x) || is.integer(x)) {
    if (length(x) != 1L) stop("zh_to_json: numeric value must be length 1")
    return(.zh_encode_number(x))
  }
  if (is.character(x)) {
    if (length(x) != 1L) stop("zh_to_json: character value must be length 1")
    if (is.na(x)) return("null")
    return(paste0("\"", .zh_json_escape(x), "\""))
  }
  if (is.list(x)) {
    if (zh_is_object(x)) {
      nms <- names(x)
      if (is.null(nms)) nms <- character(0)
      if (length(nms) == 0L) return("{}")
      parts <- character(length(nms))
      for (i in seq_along(nms)) {
        key <- paste0("\"", .zh_json_escape(nms[[i]]), "\"")
        parts[[i]] <- paste0(key, ":", zh_to_json(x[[i]]))
      }
      return(paste0("{", paste(parts, collapse = ","), "}"))
    }
    if (length(x) == 0L) return("[]")
    parts <- vapply(x, zh_to_json, character(1))
    return(paste0("[", paste(parts, collapse = ","), "]"))
  }
  stop("zh_to_json: unsupported R value type: ", paste(class(x), collapse = "/"))
}

.zh_utf8_bytes <- function(cp) {
  if (cp <= 0x7f) return(as.integer(cp))
  if (cp <= 0x7ff) {
    return(as.integer(c(0xC0 + floor(cp / 64), 0x80 + cp %% 64)))
  }
  if (cp <= 0xffff) {
    return(as.integer(c(
      0xE0 + floor(cp / 4096),
      0x80 + floor(cp / 64) %% 64,
      0x80 + cp %% 64
    )))
  }
  as.integer(c(
    0xF0 + floor(cp / 262144),
    0x80 + floor(cp / 4096) %% 64,
    0x80 + floor(cp / 64) %% 64,
    0x80 + cp %% 64
  ))
}

.zh_hex4 <- function(bytes, pos) {
  if (pos + 3L > length(bytes)) {
    stop("invalid JSON: truncated \\u escape")
  }
  hex <- rawToChar(as.raw(bytes[pos:(pos + 3L)]))
  if (!grepl("^[0-9A-Fa-f]{4}$", hex)) {
    stop("invalid JSON: bad \\u escape")
  }
  strtoi(hex, base = 16L)
}

zh_from_json <- function(text) {
  if (!is.character(text) || length(text) != 1L || is.na(text)) {
    stop("zh_from_json: input must be a length-1 string")
  }
  text <- enc2utf8(text)
  bytes <- as.integer(charToRaw(text))
  n <- length(bytes)
  st <- new.env(parent = emptyenv())
  st$pos <- 1L

  peek <- function() {
    if (st$pos <= n) bytes[[st$pos]] else -1L
  }

  skip_ws <- function() {
    while (st$pos <= n && bytes[[st$pos]] %in% c(32L, 9L, 10L, 13L)) {
      st$pos <- st$pos + 1L
    }
  }

  expect_byte <- function(b, what) {
    if (st$pos > n || bytes[[st$pos]] != b) {
      stop("invalid JSON: expected ", what)
    }
    st$pos <- st$pos + 1L
  }

  parse_string <- function() {
    expect_byte(34L, "\"")
    out <- integer(0)
    repeat {
      if (st$pos > n) stop("invalid JSON: unterminated string")
      b <- bytes[[st$pos]]
      st$pos <- st$pos + 1L
      if (b == 34L) break
      if (b == 92L) {
        if (st$pos > n) stop("invalid JSON: unterminated escape")
        e <- bytes[[st$pos]]
        st$pos <- st$pos + 1L
        if (e == 34L) {
          out <- c(out, 34L)
        } else if (e == 92L) {
          out <- c(out, 92L)
        } else if (e == 47L) {
          out <- c(out, 47L)
        } else if (e == 98L) {
          out <- c(out, 8L)
        } else if (e == 102L) {
          out <- c(out, 12L)
        } else if (e == 110L) {
          out <- c(out, 10L)
        } else if (e == 114L) {
          out <- c(out, 13L)
        } else if (e == 116L) {
          out <- c(out, 9L)
        } else if (e == 117L) {
          cp <- .zh_hex4(bytes, st$pos)
          st$pos <- st$pos + 4L
          if (cp >= 0xD800 && cp <= 0xDBFF) {
            if (st$pos + 5L <= n &&
                bytes[[st$pos]] == 92L &&
                bytes[[st$pos + 1L]] == 117L) {
              low <- .zh_hex4(bytes, st$pos + 2L)
              if (low >= 0xDC00 && low <= 0xDFFF) {
                cp <- 0x10000 + (cp - 0xD800) * 1024 + (low - 0xDC00)
                st$pos <- st$pos + 6L
              } else {
                stop("invalid JSON: bad surrogate pair")
              }
            } else {
              stop("invalid JSON: bad surrogate pair")
            }
          }
          out <- c(out, .zh_utf8_bytes(cp))
        } else {
          stop("invalid JSON: unsupported escape")
        }
      } else {
        if (b < 32L) stop("invalid JSON: control character in string")
        out <- c(out, b)
      }
    }
    s <- rawToChar(as.raw(out))
    Encoding(s) <- "UTF-8"
    s
  }

  parse_number <- function() {
    start <- st$pos
    while (st$pos <= n && bytes[[st$pos]] %in% c(
      45L, 43L, 46L, 48L, 49L, 50L, 51L, 52L, 53L, 54L, 55L, 56L, 57L,
      101L, 69L
    )) {
      st$pos <- st$pos + 1L
    }
    if (st$pos == start) stop("invalid JSON: unexpected character")
    token <- rawToChar(as.raw(bytes[start:(st$pos - 1L)]))
    val <- suppressWarnings(as.numeric(token))
    if (is.na(val)) stop("invalid JSON: bad number")
    val
  }

  parse_literal <- function(word, value) {
    len <- nchar(word)
    if (st$pos + len - 1L > n) stop("invalid JSON: truncated literal")
    got <- rawToChar(as.raw(bytes[st$pos:(st$pos + len - 1L)]))
    if (!identical(got, word)) stop("invalid JSON: bad literal")
    st$pos <- st$pos + len
    value
  }

  parse_object <- function() {
    expect_byte(123L, "{")
    skip_ws()
    fields <- list()
    if (peek() == 125L) {
      st$pos <- st$pos + 1L
      return(structure(fields, class = c("zh_json_object", "list")))
    }
    repeat {
      skip_ws()
      if (peek() != 34L) stop("invalid JSON: object key must be a string")
      key <- parse_string()
      skip_ws()
      expect_byte(58L, ":")
      val <- parse_value()
      fields[key] <- list(val)
      skip_ws()
      b <- peek()
      if (b == 44L) {
        st$pos <- st$pos + 1L
        next
      }
      if (b == 125L) {
        st$pos <- st$pos + 1L
        break
      }
      stop("invalid JSON: expected ',' or '}'")
    }
    structure(fields, class = c("zh_json_object", "list"))
  }

  parse_array <- function() {
    expect_byte(91L, "[")
    skip_ws()
    vals <- list()
    if (peek() == 93L) {
      st$pos <- st$pos + 1L
      return(structure(vals, class = c("zh_json_array", "list")))
    }
    repeat {
      val <- parse_value()
      vals[length(vals) + 1L] <- list(val)
      skip_ws()
      b <- peek()
      if (b == 44L) {
        st$pos <- st$pos + 1L
        next
      }
      if (b == 93L) {
        st$pos <- st$pos + 1L
        break
      }
      stop("invalid JSON: expected ',' or ']'")
    }
    structure(vals, class = c("zh_json_array", "list"))
  }

  parse_value <- function() {
    skip_ws()
    if (st$pos > n) stop("invalid JSON: unexpected end of input")
    b <- bytes[[st$pos]]
    if (b == 123L) return(parse_object())
    if (b == 91L) return(parse_array())
    if (b == 34L) return(parse_string())
    if (b == 116L) return(parse_literal("true", TRUE))
    if (b == 102L) return(parse_literal("false", FALSE))
    if (b == 110L) return(parse_literal("null", NULL))
    parse_number()
  }

  value <- parse_value()
  skip_ws()
  if (st$pos <= n) stop("invalid JSON: trailing characters")
  value
}