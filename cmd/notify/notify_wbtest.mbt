///|
test "incomplete input takes precedence over room changes and notices" {
  assert_eq(action(0, 0), "KEEP")
  assert_eq(action(0, 1), "REVIEW_NOTICE")
  assert_eq(action(1, 1), "RESCHEDULE")
  assert_eq(action(2, 1), "REVIEW_INPUT")
}
