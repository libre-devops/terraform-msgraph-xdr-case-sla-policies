# What the README gives a caller for a test of their own configuration, used here on an example.

mock_provider "msgraph" {}

run "plan" {
  command = plan

  module {
    source = "./examples/minimal"
  }

  assert {
    condition     = output.sla_policies["High severity incident response"].enabled
    error_message = "The policy for high priority incidents should be on."
  }
}
