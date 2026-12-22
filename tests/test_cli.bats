#!/usr/bin/env bats

setup() {
  export CLI="${BATS_TEST_DIRNAME}/../bin/jira"
  export PATH="${BATS_TEST_DIRNAME}/fixtures/bin:${PATH}"
  export JIRA_CREDENTIALS_FILE="${BATS_TEST_TMPDIR}/credentials"
  export JIRA_TEST_CURL_LOG="${BATS_TEST_TMPDIR}/curl.log"
  export JIRA_TEST_OPEN_LOG="${BATS_TEST_TMPDIR}/open.log"
  export JIRA_TEST_RESPONSE_FILE="${BATS_TEST_DIRNAME}/fixtures/search.json"
  export JIRA_TEST_HTTP_STATUS=200

  cat > "${JIRA_CREDENTIALS_FILE}" <<'CREDENTIALS'
JIRA_DOMAIN=jira.example.test
JIRA_TOKEN=test-token
CREDENTIALS
}

@test "help works without credentials" {
  export JIRA_CREDENTIALS_FILE="${BATS_TEST_TMPDIR}/missing"
  run "${CLI}" --help
  [ "${status}" -eq 0 ]
  [[ "${output}" == *"Usage:"* ]]
  [ ! -e "${JIRA_TEST_CURL_LOG}" ]
}

@test "version works through a chain of symlinks" {
  ln -s "${CLI}" "${BATS_TEST_TMPDIR}/original"
  ln -s original "${BATS_TEST_TMPDIR}/jira"
  run "${BATS_TEST_TMPDIR}/jira" --version
  [ "${status}" -eq 0 ]
  [[ "${output}" =~ ^jira\ [0-9]+\.[0-9]+\.[0-9]+$ ]]
}

@test "unknown commands fail before contacting Jira" {
  run "${CLI}" unknown
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"Unknown command"* ]]
  [ ! -e "${JIRA_TEST_CURL_LOG}" ]
}

@test "search requires a JQL expression" {
  run "${CLI}" issues search
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"requires a JQL expression"* ]]
  [ ! -e "${JIRA_TEST_CURL_LOG}" ]
}

@test "invalid result limits fail before contacting Jira" {
  run "${CLI}" issues assigned --limit 0
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"--limit must be between 1 and 1000"* ]]
  [ ! -e "${JIRA_TEST_CURL_LOG}" ]
}

@test "assigned issues return normalized JSON and request the selected limit" {
  run "${CLI}" issues assigned --json --limit 3
  [ "${status}" -eq 0 ]
  printf '%s' "${output}" | jq -e 'length == 1 and .[0].key == "DEMO-1" and .[0].summary == "Example task" and .[0].url == "https://jira.example.test/browse/DEMO-1"' >/dev/null
  grep -Fx 'maxResults=3' "${JIRA_TEST_CURL_LOG}"
  grep -Fx 'jql=assignee = currentUser() AND statusCategory != Done ORDER BY updated DESC' "${JIRA_TEST_CURL_LOG}"
}

@test "due issues request the selected date range" {
  run "${CLI}" issues due --within 14d --json
  [ "${status}" -eq 0 ]
  printf '%s' "${output}" | jq -e '.[0].due_date == "2026-01-15"' >/dev/null
  grep -F 'endOfDay("+14d")' "${JIRA_TEST_CURL_LOG}"
}

@test "issue info returns selected fields" {
  export JIRA_TEST_RESPONSE_FILE="${BATS_TEST_DIRNAME}/fixtures/issue.json"
  run "${CLI}" issue info DEMO-1 --json
  [ "${status}" -eq 0 ]
  printf '%s' "${output}" | jq -e '.key == "DEMO-1" and .fields.summary == "Example task"' >/dev/null
  grep -Fx 'https://jira.example.test/rest/api/2/issue/DEMO-1' "${JIRA_TEST_CURL_LOG}"
}

@test "issue comments return author and body" {
  export JIRA_TEST_RESPONSE_FILE="${BATS_TEST_DIRNAME}/fixtures/comments.json"
  run "${CLI}" issue comments DEMO-1 --json --limit 2
  [ "${status}" -eq 0 ]
  printf '%s' "${output}" | jq -e '.comments[0].author == "Example User" and .comments[0].body == "Example comment"' >/dev/null
  grep -Fx 'maxResults=2' "${JIRA_TEST_CURL_LOG}"
}

@test "issue open uses the configured instance and mocked browser opener" {
  run "${CLI}" issue open DEMO-1
  [ "${status}" -eq 0 ]
  [ "$(cat "${JIRA_TEST_OPEN_LOG}")" = 'https://jira.example.test/browse/DEMO-1' ]
  [ ! -e "${JIRA_TEST_CURL_LOG}" ]
}

@test "API errors report the HTTP status and message" {
  export JIRA_TEST_RESPONSE_FILE="${BATS_TEST_DIRNAME}/fixtures/error.json"
  export JIRA_TEST_HTTP_STATUS=403
  run "${CLI}" issues assigned
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"Jira API returned HTTP 403: Access denied"* ]]
}

@test "missing credentials fail without contacting Jira" {
  export JIRA_CREDENTIALS_FILE="${BATS_TEST_TMPDIR}/missing"
  run "${CLI}" issues assigned
  [ "${status}" -eq 1 ]
  [[ "${output}" == *"Missing credentials file"* ]]
  [ ! -e "${JIRA_TEST_CURL_LOG}" ]
}
