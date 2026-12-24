#!/usr/bin/env Rscript
# Interoperability probe for LingoFuse-rAgent.

script_arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
script_path <- if (length(script_arg) > 0L) sub("^--file=", "", script_arg[[1L]]) else "R/z_agenthub_probe.R"
script_dir <- dirname(normalizePath(script_path, winslash = "/", mustWork = FALSE))
root_dir <- dirname(script_dir)
local_lib <- file.path(root_dir, "build", "r-lib")
if (dir.exists(local_lib)) {
  .libPaths(c(local_lib, .libPaths()))
}
source(file.path(root_dir, "R", "json.R"))
source(file.path(root_dir, "R", "z_agenthub_client.R"))

env_or <- function(name, fallback) {
  value <- trimws(Sys.getenv(name, unset = ""))
  if (nzchar(value)) value else fallback
}

default_probe_options <- function() {
  list(
    endpoint = env_or("Z_AGENTHUB_ENDPOINT", "ipc:z_agenthub"),
    app = env_or("Z_AGENTHUB_APP", "ZAgentHub"),
    token = env_or("Z_AGENTHUB_TOKEN", ""),
    timeout = 10000,
    session = env_or("Z_AGENTHUB_SESSION", ""),
    title = "r-agent probe",
    keep_session = FALSE,
    delete_session = FALSE,
    chat = "",
    help = FALSE
  )
}

usage <- function() {
  cat("Usage: z_agenthub_probe.R [--endpoint ADDR] [--app APP] [--token TOKEN]\n", file = stderr())
  cat("  [--timeout MS] [--session ID] [--title TEXT] [--keep-session] [--chat MESSAGE]\n", file = stderr())
  cat("  [--delete-session]\n", file = stderr())
}

parse_args <- function(args) {
  opts <- default_probe_options()
  i <- 1L
  while (i <= length(args)) {
    arg <- args[[i]]
    if (arg %in% c("--help", "-h")) {
      opts$help <- TRUE
      i <- i + 1L
      next
    }
    if (identical(arg, "--keep-session")) {
      opts$keep_session <- TRUE
      i <- i + 1L
      next
    }
    if (identical(arg, "--delete-session")) {
      opts$delete_session <- TRUE
      i <- i + 1L
      next
    }

    key <- arg
    val <- NULL
    if (grepl("^--[^=]+=", arg)) {
      key <- sub("=.*$", "", arg)
      val <- sub("^[^=]+=", "", arg)
    }
    if (key %in% c("--endpoint", "--app", "--token", "--timeout", "--session", "--title", "--chat")) {
      if (is.null(val)) {
        if (i == length(args)) stop("missing value for ", key)
        i <- i + 1L
        val <- args[[i]]
      }
      if (key == "--timeout") {
        num <- suppressWarnings(as.numeric(val))
        if (is.na(num) || !is.finite(num) || num <= 0) stop("timeout must be a positive number")
        opts$timeout <- num
      } else if (key == "--endpoint") {
        opts$endpoint <- val
      } else if (key == "--app") {
        opts$app <- val
      } else if (key == "--token") {
        opts$token <- val
      } else if (key == "--session") {
        opts$session <- val
      } else if (key == "--title") {
        opts$title <- val
      } else if (key == "--chat") {
        opts$chat <- val
      }
      i <- i + 1L
      next
    }
    stop("unexpected argument: ", arg)
  }
  opts
}

run_probe <- function(opts) {
  timeout_ms <- if (is.numeric(opts$timeout) && opts$timeout > 0) opts$timeout else 10000
  client <- zh_client(zh_options(
    endpoint = opts$endpoint,
    app_name = opts$app,
    timeout_ms = timeout_ms,
    token = opts$token
  ))
  on.exit(zh_close(client), add = TRUE)

  zh_connect(client)
  info <- zh_service_info(client)
  health <- zh_health(client)
  manifest <- zh_manifest(client)
  tools <- zh_tools(client)

  created_here <- FALSE
  session_id <- trimws(opts$session)
  if (!nzchar(session_id)) {
    created <- zh_create_session(client, title = opts$title, agent = "default")
    session_id <- created$id
    created_here <- TRUE
  }

  session <- zh_get_session(client, session_id)
  listed <- zh_list_sessions(client, limit = 100)
  list_contains <- FALSE
  if (length(listed$sessions) > 0L) {
    for (idx in seq_along(listed$sessions)) {
      item <- listed$sessions[[idx]]
      if (is.list(item) && identical(.zh_trim_scalar(item$id), session_id)) {
        list_contains <- TRUE
        break
      }
    }
  }

  service_name <- info[["name"]]
  if (is.null(service_name)) service_name <- info[["service"]]
  apis <- info[["apis"]]
  tools_arr <- tools[["tools"]]
  result <- zh_object(
    language = "r",
    client = "LingoFuse-rAgent",
    endpoint = opts$endpoint,
    app = opts$app,
    service = service_name,
    version = info[["version"]],
    app_name = info[["app_name"]],
    apis_count = length(apis),
    health_ok = isTRUE(health[["ok"]]),
    manifest_kind = manifest[["kind"]],
    tools_count = length(tools_arr),
    session_id = session_id,
    session_title = session[["title"]],
    session_ok = identical(.zh_trim_scalar(session[["id"]]), session_id),
    list_count = listed$count,
    list_contains_session = list_contains,
    roundtrip = TRUE
  )

  if (nzchar(trimws(opts$chat))) {
    chat_result <- tryCatch(
      zh_chat(client, opts$chat, session_id = session_id),
      error = function(e) e
    )
    if (inherits(chat_result, "error")) {
      result[["chat_ok"]] <- FALSE
      result[["chat_error"]] <- conditionMessage(chat_result)
    } else {
      result[["chat_ok"]] <- TRUE
      result[["chat_task_id"]] <- chat_result$task_id
      result[["chat_answer"]] <- chat_result$answer
    }
  }

  if ((created_here && !isTRUE(opts$keep_session)) || isTRUE(opts$delete_session)) {
    zh_delete_session(client, session_id)
    result[["session_deleted"]] <- TRUE
  }

  result
}

args <- commandArgs(trailingOnly = TRUE)
opts <- tryCatch(parse_args(args), error = function(e) e)
if (inherits(opts, "error")) {
  cat("[r-agent probe] ", conditionMessage(opts), "\n", sep = "", file = stderr())
  usage()
  quit(status = 2L)
}
if (isTRUE(opts$help)) {
  usage()
  quit(status = 0L)
}

result <- tryCatch(run_probe(opts), error = function(e) e)
if (inherits(result, "error")) {
  cat("[r-agent probe] ERROR: ", conditionMessage(result), "\n", sep = "", file = stderr())
  quit(status = 1L)
}
cat(zh_to_json(result), "\n", sep = "")