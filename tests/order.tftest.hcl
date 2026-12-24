# What waits for what. -target plans one resource and all that it waits for, so a check that is missing from
# that plan is not waited for.

mock_provider "msgraph" {}

variables {
  # The names are the same to Graph, and one of the two has something wrong with it as well.
  sla_policies = {
    "Triage" = {
      case_type     = "incidentCase"
      exit_criteria = [{ property = "status", values = ["Closed"] }]
      default_timer = { breach_threshold_in_minutes = 480 }
    }
    "TRIAGE" = {
      case_type     = "incidentCase"
      exit_criteria = []
      default_timer = { breach_threshold_in_minutes = 480 }
    }
  }
}

run "a_policy_waits_for_every_check" {
  command = plan

  plan_options {
    target = [msgraph_resource.sla_policy]
  }

  expect_failures = [terraform_data.guard, terraform_data.case_type]
}

run "the_optional_parts_wait_for_every_check" {
  command = plan

  plan_options {
    target = [msgraph_update_resource.optional_parts]
  }

  expect_failures = [terraform_data.guard, terraform_data.case_type]
}
