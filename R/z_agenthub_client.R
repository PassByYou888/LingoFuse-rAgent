# Z-AgentHub official R client over the LingoFuse JSON protocol.

zh_default_endpoint <- function() "ipc:z_agenthub"
zh_default_app_name <- function() "ZAgentHub"
zh_default_timeout_ms <- function() 10000

zh_options <- function(endpoint = "ipc:z_agenthub",
                       app_name = "ZAgentHub",
                       timeout_ms = 10000,
                       token = "") {
  if (is.null(endpoint) || !is.character(endpoint) || length(endpoint) != 1L || is.na(endpoint)) {
    stop("zh_options: endpoint must be a length-1 string")
  }
  endpoint <- trimws(endpoint)
  if (!nzchar(endpoint)) endpoint <- zh_default_endpoint()

  if (is.null(app_name) || !is.character(app_name) || length(app_name) != 1L || is.na(app_name)) {
    stop("zh_options: app_name must be a length-1 string")
  }
  app_name <- trimws(app_name)
  if (!nzchar(app_name)) app_name <- zh_default_app_name()

  if (is.null(timeout_ms) || !is.numeric(timeout_ms) || length(timeout_ms) != 1L ||
      is.na(timeout_ms) || !is.finite(timeout_ms) || timeout_ms <= 0) {
    stop("zh_options: timeout_ms must be a positive number")
  }

  if (is.null(token)) token <- ""
  if (!is.character(token) || length(token) != 1L || is.na(token)) {
    stop("zh_options: token must be a length-1 string")
  }
  token <- trimws(token)

  list(
    endpoint = endpoint,
    app_name = app_name,
    timeout_ms = as.numeric(timeout_ms),
    token = token
  )
}

.zh_normalize_options <- function(options) {
  if (is.null(options)) return(zh_options())
  if (!is.list(options)) stop("zh_client: options must be a list from zh_options()")
  endpoint <- if (is.null(options$endpoint)) zh_default_endpoint() else options$endpoint
  app_name <- if (is.null(options$app_name)) zh_default_app_name() else options$app_name
  timeout_ms <- if (is.null(options$timeout_ms)) zh_default_timeout_ms() else options$timeout_ms
  token <- if (is.null(options$token)) "" else options$token
  zh_options(endpoint = endpoint, app_name = app_name, timeout_ms = timeout_ms, token = token)
}

zh_api_condition <- function(api, code, message, status = NULL, payload = NULL) {
  structure(
    list(
      message = as.character(message)[1L],
      call = NULL,
      api = api,
      code = code,
      status = status,
      payload = payload
    ),
    class = c("z_agenthub_api_error", "error", "condition")
  )
}

.zh_stop_api <- function(api, code, message, status = NULL, payload = NULL) {
  stop(zh_api_condition(api, code, message, status, payload))
}

.zh_is_scalar_string <- function(x) {
  is.character(x) && length(x) == 1L && !is.na(x)
}

.zh_trim_scalar <- function(x) {
  if (!.zh_is_scalar_string(x)) return("")
  trimws(x)
}

zh_client <- function(options = zh_options(), transport = NULL) {
  opts <- .zh_normalize_options(options)
  if (!is.null(transport) && !is.list(transport)) {
    stop("zh_client: transport must be NULL or a list with call/close functions")
  }
  client <- new.env(parent = emptyenv())
  client$options <- opts
  client$transport <- transport
  class(client) <- c("z_agenthub_client", "environment")
  client
}

zh_lingofuse_transport <- function(options) {
  opts <- .zh_normalize_options(options)
  if (!requireNamespace("lingofuse", quietly = TRUE)) {
    .zh_stop_api(
      "connect", "CONNECT_FAILED",
      "R package 'lingofuse' is not installed; run build.ps1 or R CMD INSTALL vendor/lingofuse"
    )
  }

  loaded <- tryCatch(lingofuse::lf_is_loaded(), error = function(e) FALSE)
  if (!isTRUE(loaded)) {
    runtime_dir <- Sys.getenv("LINGOFUSE_RUNTIME", unset = "")
    if (!nzchar(runtime_dir)) {
      runtime_dir <- tryCatch(lingofuse::lf_find_runtime(), error = function(e) NULL)
    }
    if (is.null(runtime_dir) || !nzchar(runtime_dir)) {
      .zh_stop_api(
        "connect", "CONNECT_FAILED",
        "LingoFuse runtime not found; set LINGOFUSE_RUNTIME to the runtime directory"
      )
    }
    tryCatch(
      lingofuse::lf_load(runtime_dir),
      error = function(e) {
        .zh_stop_api(
          "connect", "CONNECT_FAILED",
          paste0("failed to load LingoFuse runtime: ", conditionMessage(e))
        )
      }
    )
  }

  tryCatch({
    lingofuse::lf_set_opt_console_output(FALSE)
    lingofuse::lf_set_opt_quiet(TRUE)
    lingofuse::lf_set_opt_wait_connection_timeout(as.integer(ceiling(opts$timeout_ms)))
  }, error = function(e) NULL)

  tag <- tryCatch(
    lingofuse::lf_prepare_client(opts$endpoint),
    error = function(e) {
      .zh_stop_api(
        "connect", "CONNECT_FAILED",
        paste0("failed to prepare LingoFuse client: ", conditionMessage(e))
      )
    }
  )
  if (is.numeric(tag) && length(tag) == 1L && !is.na(tag) && tag < 0) {
    .zh_stop_api(
      "connect", "CONNECT_FAILED",
      paste0("invalid or duplicate LingoFuse endpoint: ", opts$endpoint)
    )
  }

  started <- tryCatch(lingofuse::lf_prepare_done(), error = function(e) 0L)
  running <- isTRUE(tryCatch(lingofuse::lf_check_main_thread(), error = function(e) FALSE))
  if (!identical(as.integer(started), 1L) && !running) {
    .zh_stop_api("connect", "CONNECT_FAILED", "LingoFuse main thread did not start")
  }

  list(
    call = function(api_name, payload_json, timeout_ms) {
      raw <- tryCatch(
        lingofuse::lf_call(
          opts$app_name, api_name, payload_json,
          timeout_ms = as.numeric(timeout_ms)
        ),
        error = function(e) {
          .zh_stop_api(api_name, "CALL_FAILED", conditionMessage(e))
        }
      )
      if (is.null(raw) || length(raw) == 0L || is.na(raw[[1L]]) || !nzchar(raw[[1L]])) {
        .zh_stop_api(
          api_name, "CALL_TIMEOUT",
          paste0("no response from ", opts$app_name, " within ", timeout_ms, " ms")
        )
      }
      tryCatch(
        zh_from_json(raw[[1L]]),
        error = function(e) {
          .zh_stop_api(
            api_name, "INVALID_RESPONSE",
            paste0("invalid JSON response: ", conditionMessage(e))
          )
        }
      )
    },
    close = function() {
      tryCatch(lingofuse::lf_clear_network_event(), error = function(e) NULL)
      tryCatch(lingofuse::lf_cleanup(), error = function(e) NULL)
      invisible(NULL)
    }
  )
}

zh_ensure_transport <- function(client) {
  if (!is.null(client$transport)) {
    if (!is.list(client$transport) || !is.function(client$transport$call)) {
      .zh_stop_api("connect", "CONNECT_FAILED", "transport must provide a call function")
    }
    return(client$transport)
  }
  tr <- zh_lingofuse_transport(client$options)
  client$transport <- tr
  tr
}

zh_connect <- function(client) {
  if (!inherits(client, "z_agenthub_client")) stop("zh_connect: client must be a z_agenthub_client")
  invisible(zh_ensure_transport(client))
}

zh_close <- function(client) {
  if (!inherits(client, "z_agenthub_client")) stop("zh_close: client must be a z_agenthub_client")
  tr <- client$transport
  client$transport <- NULL
  if (!is.null(tr) && is.list(tr) && is.function(tr$close)) {
    tryCatch(tr$close(), error = function(e) NULL)
  }
  invisible(NULL)
}

zh_call_raw <- function(client, api_name, payload = NULL) {
  if (!inherits(client, "z_agenthub_client")) {
    stop("zh_call_raw: client must be a z_agenthub_client")
  }
  api_name <- .zh_trim_scalar(api_name)
  if (!nzchar(api_name)) {
    stop("zh_call_raw: api_name must be a non-empty string")
  }
  if (is.null(payload)) {
    body <- zh_object()
  } else {
    if (!is.list(payload)) stop("zh_call_raw: payload must be a named list or NULL")
    if (length(payload) == 0L) {
      body <- zh_object()
    } else if (!zh_is_object(payload)) {
      stop("zh_call_raw: payload must be a named list")
    } else {
      body <- payload
    }
  }

  if (nzchar(client$options$token) && is.null(body[["token"]])) {
    body[["token"]] <- client$options$token
  }
  payload_json <- zh_to_json(body)
  transport <- zh_ensure_transport(client)
  if (!is.list(transport) || !is.function(transport$call)) {
    .zh_stop_api(api_name, "CONNECT_FAILED", "transport must provide a call function")
  }
  response <- transport$call(api_name, payload_json, client$options$timeout_ms)
  if (!zh_is_object(response)) {
    .zh_stop_api(api_name, "INVALID_RESPONSE", "response must be a JSON object", payload = response)
  }
  response
}

.zh_unwrap_response <- function(api_name, response) {
  ok <- response[["ok"]]
  if (!is.logical(ok) || length(ok) != 1L || is.na(ok)) {
    .zh_stop_api(api_name, "INVALID_RESPONSE", "response is missing the ok field", payload = response)
  }
  if (!ok) {
    status <- response[["status"]]
    if (!is.numeric(status) || length(status) != 1L || is.na(status)) status <- NULL
    message <- response[["error"]]
    if (is.null(message) || !is.character(message) || length(message) != 1L || !nzchar(message)) {
      message <- paste0("API ", api_name, " failed")
    }
    .zh_stop_api(api_name, "API_ERROR", message, status = status, payload = response)
  }
  data <- response[["data"]]
  if (is.null(data)) return(zh_object())
  if (!zh_is_object(data)) {
    .zh_stop_api(api_name, "INVALID_RESPONSE", "data field is not a JSON object", payload = response)
  }
  data
}

zh_request_data <- function(client, api_name, payload = NULL) {
  response <- zh_call_raw(client, api_name, payload)
  .zh_unwrap_response(api_name, response)
}

zh_service_info <- function(client) {
  api_name <- "service_info"
  response <- zh_call_raw(client, api_name)
  ok <- response[["ok"]]
  if (is.logical(ok) && length(ok) == 1L && !is.na(ok) && !ok) {
    .zh_unwrap_response(api_name, response)
  }
  response
}

zh_health <- function(client) zh_request_data(client, "health")
zh_manifest <- function(client) zh_request_data(client, "manifest")
zh_tools <- function(client) zh_request_data(client, "tools")

zh_create_session <- function(client, title = "", agent = "default") {
  if (is.null(title)) title <- ""
  if (!is.character(title) || length(title) != 1L || is.na(title)) {
    stop("zh_create_session: title must be a length-1 string")
  }
  agent <- .zh_trim_scalar(if (is.null(agent)) "" else agent)
  if (!nzchar(agent)) agent <- "default"
  data <- zh_request_data(client, "create_session", list(title = title, agent = agent))
  session <- data[["session"]]
  if (!zh_is_object(session)) {
    .zh_stop_api("create_session", "INVALID_RESPONSE", "response contains no session")
  }
  sid <- .zh_trim_scalar(session[["id"]])
  if (!nzchar(sid)) {
    .zh_stop_api("create_session", "INVALID_RESPONSE", "session id is empty")
  }
  session
}

zh_list_sessions <- function(client, limit = 0) {
  if (is.null(limit)) limit <- 0
  if (!is.numeric(limit) || length(limit) != 1L || is.na(limit) || limit < 0) {
    stop("zh_list_sessions: limit must be a non-negative number")
  }
  payload <- zh_object()
  if (limit > 0) payload[["limit"]] <- as.numeric(limit)
  data <- zh_request_data(client, "list_sessions", payload)
  sessions <- data[["sessions"]]
  if (is.null(sessions)) {
    sessions <- zh_array()
  } else if (!zh_is_array(sessions)) {
    .zh_stop_api("list_sessions", "INVALID_RESPONSE", "sessions field is not an array")
  }
  count <- data[["count"]]
  if (!is.numeric(count) || length(count) != 1L || is.na(count) || count <= 0) {
    count <- length(sessions)
  }
  list(sessions = sessions, count = as.numeric(count))
}

.zh_require_session_id <- function(fn_name, session_id) {
  sid <- .zh_trim_scalar(session_id)
  if (!nzchar(sid)) stop(fn_name, ": session_id must be a non-empty string")
  sid
}

zh_get_session <- function(client, session_id) {
  sid <- .zh_require_session_id("zh_get_session", session_id)
  data <- zh_request_data(client, "get_session", list(session_id = sid))
  session <- data[["session"]]
  if (!zh_is_object(session)) {
    .zh_stop_api("get_session", "INVALID_RESPONSE", "response contains no session")
  }
  if (!nzchar(.zh_trim_scalar(session[["id"]]))) {
    .zh_stop_api("get_session", "INVALID_RESPONSE", "session id is empty")
  }
  session
}

zh_delete_session <- function(client, session_id) {
  sid <- .zh_require_session_id("zh_delete_session", session_id)
  zh_request_data(client, "delete_session", list(session_id = sid))
  invisible(NULL)
}

zh_chat <- function(client, message, session_id = NULL, agent = NULL, wait = TRUE) {
  if (!is.character(message) || length(message) != 1L || is.na(message)) {
    stop("zh_chat: message must be a length-1 string")
  }
  if (!is.logical(wait) || length(wait) != 1L || is.na(wait)) {
    stop("zh_chat: wait must be TRUE or FALSE")
  }
  payload <- list(message = message, wait = wait)
  sid <- .zh_trim_scalar(if (is.null(session_id)) "" else session_id)
  if (nzchar(sid)) payload[["session_id"]] <- sid
  ag <- .zh_trim_scalar(if (is.null(agent)) "" else agent)
  if (nzchar(ag)) payload[["agent"]] <- ag

  data <- zh_request_data(client, "chat", payload)
  raw_task <- data[["task"]]
  task <- if (zh_is_object(raw_task)) raw_task else zh_object()
  task_id <- .zh_trim_scalar(data[["task_id"]])
  if (!nzchar(task_id)) task_id <- .zh_trim_scalar(task[["id"]])
  if (!nzchar(task_id)) {
    .zh_stop_api("chat", "INVALID_RESPONSE", "chat returned no task id")
  }
  if (!nzchar(.zh_trim_scalar(task[["id"]]))) task[["id"]] <- task_id

  list(
    session_id = if (is.character(data[["session_id"]]) && length(data[["session_id"]]) == 1L) data[["session_id"]] else "",
    task_id = task_id,
    task = task,
    answer = zh_extract_answer(task)
  )
}

zh_extract_answer <- function(task) {
  if (!zh_is_object(task)) return("")
  result <- task[["result"]]
  if (zh_is_object(result)) {
    answer <- result[["answer"]]
    if (is.character(answer) && length(answer) == 1L && !is.na(answer)) return(answer)
  }
  answer <- task[["answer"]]
  if (is.character(answer) && length(answer) == 1L && !is.na(answer)) return(answer)
  ""
}