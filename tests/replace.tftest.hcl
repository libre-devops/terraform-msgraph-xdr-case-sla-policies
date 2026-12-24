# What the next run does to policies that the first one made. A mocked resource that is only changed
# keeps its id, and one that is made again gets another, which is how these tests tell the two apart. In a
# file of its own, because the runs of one file share their state.

mock_provider "msgraph" {}

variables {
  sound = {
    case_type     = "incidentCase"
    exit_criteria = [{ property = "status", values = ["Closed"] }]
    default_timer = { breach_threshold_in_minutes = 480 }
  }
}

run "made" {
  variables {
    sla_policies = { "Moved" = var.sound, "Reworded" = var.sound }
  }
}

run "a_new_case_type_makes_the_policy_again" {
  variables {
    sla_policies = {
      "Moved" = merge(var.sound, { case_type = "genericCase" })
      # Its case type is marked as well, which the plan takes for a change of what it is given.
      "Reworded" = merge(var.sound, { case_type = sensitive("incidentCase"), description = "New words.", enabled = false })
    }
  }

  override_resource {
    target = msgraph_resource.sla_policy
    values = { id = "made in this run", resource_url = "the address of the new policy" }
  }

  override_resource {
    target = msgraph_update_resource.optional_parts
    values = { id = "sent in this run" }
  }

  assert {
    condition     = output.ids["Moved"] == "made in this run" && output.ids["Reworded"] == run.made.ids["Reworded"]
    error_message = "A new case type should replace the policy, which the provider would not do by itself, and any other change should not."
  }

  assert {
    condition     = msgraph_update_resource.optional_parts["Moved"].id == "sent in this run" && msgraph_update_resource.optional_parts["Moved"].url == "the address of the new policy"
    error_message = "The optional parts should be sent anew to a policy that was made again."
  }

  assert {
    condition     = msgraph_update_resource.optional_parts["Reworded"].id != "sent in this run"
    error_message = "The optional parts of a policy that stays should be changed in place."
  }
}

# A refresh-only plan changes no policy, so it has the ones that are there and not the ones in the input. A check
# that fails is only a warning to it, and it reads what the check refused all the same. None of that may stop it
# with an error that points into the module.
run "a_refresh_only_plan_while_the_input_is_half_edited" {
  command = plan

  plan_options {
    mode = refresh-only
  }

  variables {
    sla_policies = {
      "Added" = var.sound
      "Moved" = merge(var.sound, { case_type = null })
    }
  }

  assert {
    condition     = local.problems["Moved"] == tolist(["case_type is missing. Use incidentCase, genericCase or exposureCase."]) && length(local.problems["Added"]) == 0
    error_message = "The plan should say what is missing."
  }

  assert {
    condition     = { for name, policy in output.sla_policies : name => [policy.case_type, policy.enabled] } == { "Moved" = ["genericCase", true], "Reworded" = ["incidentCase", false] }
    error_message = "The outputs should have the policies that are there, as the last apply left them."
  }
}
