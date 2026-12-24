#!/usr/bin/env Rscript
# Z-AgentHub R client protocol self-test (mock transport, no network required).

script_arg <- grep("^--file=", commandArgs(trailingOnly = FALSE), value = TRUE)
script_path <- if (length(script_arg) > 0L) sub("^--file=", "", script_arg[[1L]]) else "tests/protocol_selftest.R"
script_dir <- dirname(normalizePath(script_path, winslash = "/", mustWork = FALSE))
root_dir <- dirname(script_dir)

source(file.path(root_dir, "R", "json.R"))
source(file.path(root_dir, "R", "z_agenthub_client.R"))

assert <- function(cond, msg) {
  if (!isTRUE(cond)) stop(msg, call. = FALSE)
}

tests <- 0L
failures <- 0L

run_case <- function(name, fn) {
  tryCatch({
    fn()
    cat("PASS ", name, "\n", sep = "")
    tests <<- tests + 1L
  }, error = function(e) {
    cat("FAIL ", name, ": ", conditionMessage(e), "\n", sep = "")
    failures <<- failures + 1L
  })
}

new_mock <- function(handler) {
  state <- new.env(parent = emptyenv())
  state$calls <- list()
  state$closed <- 0L
  list(
    call = function(api_name, payload_json, timeout_ms) {
      payload <- zh_from_json(payload_json)
      state$calls[[length(state$calls) + 1L]] <- list(
        api_name = api_name,
        payload = payload,
        timeout_ms = timeout_ms
      )
      handler(api_name, payload, timeout_ms)
    },
    close = function() {
      state$closed <- state$closed + 1L
    },
    state = state
  )
}

run_case("options: defaults, trimming, and validation", function() {
  o <- zh_options(endpoint = "  ", app_name = "  ", timeout_ms = 2500, token = "  secret  ")
  assert(identical(o$endpoint, "ipc:z_agenthub"), "blank endpoint should fall back to default")
  assert(identical(o$app_name, "ZAgentHub"), "blank app_name should fall back to default")
  assert(identical(o$timeout_ms, 2500), "timeout_ms should be preserved")
  assert(identical(o$token, "secret"), "token should be trimmed")

  bad <- tryCatch(zh_options(timeout_ms = 0), error = function(e) e)
  assert(inherits(bad, "error"), "timeout_ms=0 should be rejected")
  bad2 <- tryCatch(zh_options(timeout_ms = -5), error = function(e) e)
  assert(inherits(bad2, "error"), "negative timeout_ms should be rejected")

  c1 <- zh_client(list(endpoint = "ipc:custom", app_name = " ", timeout_ms = 10, token = ""))
  assert(identical(c1$options$endpoint, "ipc:custom"), "client should keep explicit endpoint")
  assert(identical(c1$options$app_name, "ZAgentHub"), "client should normalize blank app name")
})

run_case("call_raw: token injection and caller override", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) {
    zh_object(ok = TRUE, data = zh_object(api = api_name, token = payload[["token"]]))
  })
  c1 <- zh_client(zh_options(token = "client-token", timeout_ms = 777), tr)

  r1 <- zh_request_data(c1, "ping", list(x = 1))
  assert(identical(r1$token, "client-token"), "client token should be injected")
  call1 <- tr$state$calls[[1L]]
  assert(identical(call1$api_name, "ping"), "api name should be sent verbatim")
  assert(identical(call1$timeout_ms, 777), "timeout should be forwarded")
  assert(identical(call1$payload$x, 1), "payload field should be forwarded")

  r2 <- zh_request_data(c1, "ping", list(token = "caller-token"))
  assert(identical(r2$token, "caller-token"), "caller token should take precedence")
})

run_case("envelope: API error mapping and invalid response", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) {
    zh_object(ok = FALSE, status = 401, error = "unauthorized")
  })
  c1 <- zh_client(zh_options(), tr)
  err <- tryCatch(zh_request_data(c1, "health"), z_agenthub_api_error = function(e) e)
  assert(inherits(err, "z_agenthub_api_error"), "should raise z_agenthub_api_error")
  assert(identical(err$code, "API_ERROR"), "envelope error code should be API_ERROR")
  assert(identical(err$status, 401), "status should be preserved")
  assert(identical(err$message, "unauthorized"), "error message should be preserved")
  assert(identical(err$api, "health"), "api should be recorded")

  tr2 <- new_mock(function(api_name, payload, timeout_ms) zh_object(data = zh_object()))
  c2 <- zh_client(zh_options(), tr2)
  err2 <- tryCatch(zh_request_data(c2, "health"), z_agenthub_api_error = function(e) e)
  assert(identical(err2$code, "INVALID_RESPONSE"), "missing ok should be INVALID_RESPONSE")
})

run_case("service_info: direct object and error envelope", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) {
    zh_object(
      service = "z-agenthub",
      protocol = "lingofuse-json",
      version = "1.1.1",
      apis = zh_array("health", "chat"),
      tools = zh_array("workspace_read")
    )
  })
  c1 <- zh_client(zh_options(), tr)
  info <- zh_service_info(c1)
  assert(identical(info$service, "z-agenthub"), "service_info should return direct object")
  assert(identical(info$version, "1.1.1"), "version should be read")
  assert(length(info$apis) == 2L, "apis array should survive")
  assert(identical(tr$state$calls[[1L]]$api_name, "service_info"), "api should be service_info")

  tr2 <- new_mock(function(api_name, payload, timeout_ms) {
    zh_object(ok = FALSE, status = 500, error = "boom")
  })
  c2 <- zh_client(zh_options(), tr2)
  err <- tryCatch(zh_service_info(c2), z_agenthub_api_error = function(e) e)
  assert(identical(err$code, "API_ERROR"), "service_info error should map to API_ERROR")
  assert(identical(err$status, 500), "service_info status should be preserved")
})

run_case("sessions: create, get, list, delete", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) {
    if (identical(api_name, "create_session")) {
      return(zh_object(ok = TRUE, data = zh_object(
        session = zh_object(id = "sess_1", title = payload[["title"]], agent = payload[["agent"]])
      )))
    }
    if (identical(api_name, "get_session")) {
      return(zh_object(ok = TRUE, data = zh_object(
        session = zh_object(id = payload[["session_id"]], messages = zh_array())
      )))
    }
    if (identical(api_name, "list_sessions")) {
      return(zh_object(ok = TRUE, data = zh_object(
        sessions = zh_array(zh_object(id = "sess_1", title = "R session")),
        count = 1
      )))
    }
    if (identical(api_name, "delete_session")) {
      return(zh_object(ok = TRUE, data = zh_object(deleted = TRUE)))
    }
    stop("unexpected api: ", api_name)
  })
  c1 <- zh_client(zh_options(), tr)

  s <- zh_create_session(c1, title = "R session", agent = "  ")
  assert(identical(s$id, "sess_1"), "create_session should return session")
  assert(identical(tr$state$calls[[1L]]$payload$agent, "default"), "blank agent should default")
  assert(identical(tr$state$calls[[1L]]$payload$title, "R session"), "title should be forwarded")

  g <- zh_get_session(c1, " sess_1 ")
  assert(identical(g$id, "sess_1"), "get_session should return session")
  assert(identical(tr$state$calls[[2L]]$payload$session_id, "sess_1"), "session_id should be trimmed")

  l1 <- zh_list_sessions(c1, limit = 5)
  assert(identical(l1$count, 1), "count should be preserved")
  assert(length(l1$sessions) == 1L, "sessions array should be returned")
  assert(identical(l1$sessions[[1L]]$id, "sess_1"), "session entry should be readable")
  assert(identical(tr$state$calls[[3L]]$payload$limit, 5), "positive limit should be sent")

  l2 <- zh_list_sessions(c1, limit = 0)
  assert(identical(l2$count, 1), "count should still be returned")
  assert(!"limit" %in% names(tr$state$calls[[4L]]$payload), "zero limit should be omitted")

  res <- zh_delete_session(c1, "sess_1")
  assert(is.null(res), "delete_session should return NULL invisibly")
  assert(identical(tr$state$calls[[5L]]$api_name, "delete_session"), "delete api should be called")
  assert(identical(tr$state$calls[[5L]]$payload$session_id, "sess_1"), "delete should send session_id")
})

run_case("chat: defaults, optional fields, answer extraction", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) {
    assert(identical(api_name, "chat"), "only chat is expected")
    if (identical(payload$message, "hello")) {
      return(zh_object(ok = TRUE, data = zh_object(
        session_id = "sess_1",
        task_id = "task_1",
        task = zh_object(
          id = "task_1",
          status = "completed",
          result = zh_object(answer = "Hello from Hub!")
        )
      )))
    }
    return(zh_object(ok = TRUE, data = zh_object(
      session_id = payload$session_id,
      task = zh_object(id = "task_2", answer = "direct answer")
    )))
  })
  c1 <- zh_client(zh_options(), tr)

  r1 <- zh_chat(c1, "hello")
  p1 <- tr$state$calls[[1L]]$payload
  assert(identical(p1$wait, TRUE), "wait should default to TRUE")
  assert(!("session_id" %in% names(p1)), "empty session_id should be omitted")
  assert(!("agent" %in% names(p1)), "empty agent should be omitted")
  assert(identical(r1$task_id, "task_1"), "task_id should come from data.task_id")
  assert(identical(r1$answer, "Hello from Hub!"), "answer should come from result.answer")
  assert(identical(r1$session_id, "sess_1"), "session_id should be returned")

  r2 <- zh_chat(c1, "follow-up", session_id = " sess_1 ", agent = " coder ", wait = FALSE)
  p2 <- tr$state$calls[[2L]]$payload
  assert(identical(p2$session_id, "sess_1"), "session_id should be trimmed")
  assert(identical(p2$agent, "coder"), "agent should be trimmed")
  assert(identical(p2$wait, FALSE), "wait=FALSE should be forwarded")
  assert(identical(r2$task_id, "task_2"), "task_id should fall back to task.id")
  assert(identical(r2$task$id, "task_2"), "task.id should be preserved")
  assert(identical(r2$answer, "direct answer"), "answer should fall back to task.answer")
})

run_case("chat: missing task id is INVALID_RESPONSE", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) {
    zh_object(ok = TRUE, data = zh_object(session_id = "sess_1"))
  })
  c1 <- zh_client(zh_options(), tr)
  err <- tryCatch(zh_chat(c1, "hello"), z_agenthub_api_error = function(e) e)
  assert(inherits(err, "z_agenthub_api_error"), "should raise z_agenthub_api_error")
  assert(identical(err$code, "INVALID_RESPONSE"), "missing task id should be INVALID_RESPONSE")
  assert(identical(err$api, "chat"), "api should be chat")
})

run_case("validation: empty api name and bad arguments do not call transport", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) zh_object(ok = TRUE, data = zh_object()))
  c1 <- zh_client(zh_options(), tr)

  err <- tryCatch(zh_call_raw(c1, "   "), error = function(e) e)
  assert(inherits(err, "error"), "blank api name should be rejected")
  assert(length(tr$state$calls) == 0L, "blank api name should not call transport")

  err2 <- tryCatch(zh_call_raw(c1, "health", list(1)), error = function(e) e)
  assert(inherits(err2, "error"), "unnamed payload list should be rejected")
  assert(length(tr$state$calls) == 0L, "invalid payload should not call transport")

  err3 <- tryCatch(zh_chat(c1, "x", wait = NA), error = function(e) e)
  assert(inherits(err3, "error"), "non-boolean wait should be rejected")
  err4 <- tryCatch(zh_get_session(c1, "  "), error = function(e) e)
  assert(inherits(err4, "error"), "blank session_id should be rejected")
})

run_case("close: idempotent and safe", function() {
  tr <- new_mock(function(api_name, payload, timeout_ms) zh_object(ok = TRUE, data = zh_object()))
  c1 <- zh_client(zh_options(), tr)
  zh_close(c1)
  zh_close(c1)
  assert(tr$state$closed == 1L, "close should run exactly once")
  assert(is.null(c1$transport), "transport should be cleared")
})

run_case("json: round-trip, unicode, null, empty containers, malformed input", function() {
  obj <- zh_object(
    name = "Z-AgentHub",
    ok = TRUE,
    count = 22,
    ratio = 1.5,
    empty_obj = zh_object(),
    empty_arr = zh_array(),
    items = zh_array("a", 2, FALSE, NULL, zh_object(k = "v")),
    escaped = "quote\" slash\\ line\n中文"
  )
  json_text <- zh_to_json(obj)
  parsed <- zh_from_json(json_text)
  assert(identical(parsed$name, "Z-AgentHub"), "string should round-trip")
  assert(identical(parsed$ok, TRUE), "boolean should round-trip")
  assert(identical(parsed$count, 22), "integer should round-trip")
  assert(identical(parsed$ratio, 1.5), "float should round-trip")
  assert(zh_is_object(parsed$empty_obj), "empty object should remain an object")
  assert(zh_is_array(parsed$empty_arr) && length(parsed$empty_arr) == 0L, "empty array should remain an array")
  assert(length(parsed$items) == 5L, "array with null should keep its length")
  assert(is.null(parsed$items[[4L]]), "null array slot should be NULL")
  assert(identical(parsed$items[[5L]]$k, "v"), "nested object should round-trip")
  assert(identical(parsed$escaped, obj$escaped), "escapes and unicode should round-trip")

  err <- tryCatch(zh_from_json("{bad"), error = function(e) e)
  assert(inherits(err, "error"), "malformed JSON should be rejected")
})

if (failures > 0L) {
  cat("ProtocolSelfTest: ", tests, " passed, ", failures, " failed\n", sep = "")
  quit(status = 1L)
}
cat("ProtocolSelfTest: ", tests, " passed\n", sep = "")