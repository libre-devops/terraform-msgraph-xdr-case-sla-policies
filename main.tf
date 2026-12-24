# Two resources share each policy. msgraph_resource creates it whole and deletes it, and on a change
# sends only what changed, so the timers keep their ids. It cannot clear a part, so
# msgraph_update_resource owns the four parts that a policy can do without.

# What is wrong between policies. Their names alone decide it.
resource "terraform_data" "guard" {
  lifecycle {
    precondition {
      condition     = length(local.shared_problems) == 0
      error_message = local.shared_message
    }
  }
}

# What is wrong with each policy, and its case type. Every policy has checks of its own because Terraform
# cannot read a list while one test in it is not known: in one list for them all, the name of a user made
# in the same run would hide the mistakes in every other policy until the apply, and that can delete a
# policy before it gets here.
#
# The case type is part of a policy's address. The provider plans a new address as a change in place
# and sends nothing, so a change here has the policy deleted, and created again under its new case type.
# nonsensitive() because a mark is a change too: without it a caller who marks the input as sensitive would
# have every policy deleted and created again.
#
# This also keeps a rename in order. Terraform makes no new entry here until every policy that has to go
# is deleted, and a new policy waits for its entry. By then the old name is free, and so is the old
# policy's place among the tenant's 30.
resource "terraform_data" "case_type" {
  for_each = local.names

  input = nonsensitive(local.policies[each.key].case_type)

  lifecycle {
    precondition {
      condition     = length(local.problems[each.key]) == 0
      error_message = local.messages[each.key]
    }

    # Apart from the rest because a value, such as the name of that user, may not be known until the
    # apply. It is checked then, before this policy is created or changed.
    precondition {
      condition     = length(local.value_problems[each.key]) == 0
      error_message = local.value_messages[each.key]
    }
  }
}

# This has no retry. The provider tests an expression against answers that worked as well, so one that
# happened to fit a policy's own words would send the POST that creates it again. Graph would refuse the
# name it has just taken, and the policy would be in nobody's state.
resource "msgraph_resource" "sla_policy" {
  for_each = local.names

  url         = "security/caseManagement/caseTypeConfigurations/${local.address_types[each.key]}/slaPolicies"
  api_version = var.api_version
  body        = local.bodies[each.key]

  update_method           = "PATCH"
  ignore_missing_property = var.ignore_missing_property

  response_export_values = {
    created_at = "createdDateTime"
    created_by = "createdBy"
    timer_ids  = "timers[].policyTimerId"
    updated_at = "lastModifiedDateTime"
    updated_by = "lastModifiedBy"
  }

  timeouts {
    create = var.timeouts.create
    delete = var.timeouts.delete
    read   = var.timeouts.read
    update = var.timeouts.update
  }

  lifecycle {
    replace_triggered_by = [terraform_data.case_type[each.key]]
  }

  # The policy's own checks come before it already, with its case type. This has the checks between policies
  # come before it as well, which an apply with -target would leave out.
  depends_on = [terraform_data.guard]
}

# All four parts go out together every time, null for one that is not set. That clears a part taken out
# of the configuration, and one that someone added in the portal. Destroying this sends nothing.
resource "msgraph_update_resource" "optional_parts" {
  for_each = local.names

  url         = msgraph_resource.sla_policy[each.key].resource_url
  api_version = var.api_version
  body        = local.optional_parts[each.key]

  update_method           = "PATCH"
  ignore_missing_property = var.ignore_missing_property

  response_export_values = {
    updated_at = "lastModifiedDateTime"
    updated_by = "lastModifiedBy"
  }

  retry = length(coalesce(var.retry_error_message_regex, [])) == 0 ? null : { error_message_regex = var.retry_error_message_regex }

  timeouts {
    create = var.timeouts.create
    delete = var.timeouts.delete
    read   = var.timeouts.read
    update = var.timeouts.update
  }

  lifecycle {
    # A policy made again has a new address, which the provider plans as a change in place, and then
    # fails on an id it did not expect.
    replace_triggered_by = [msgraph_resource.sla_policy[each.key].id]

    # An import takes whatever policy it is given, and Graph's answers do not say which case type one is
    # for, so nothing else would notice the wrong one. The same is left by an apply in which a caller's
    # create_before_destroy had the new policy asked for first, and Graph refused it. This is not a
    # postcondition on the policy because Terraform runs that after a create that Graph refused too, and adds
    # an error that misleads.
    precondition {
      condition     = lower(coalesce(local.actual_case_types[each.key], local.address_types[each.key])) == lower(local.address_types[each.key])
      error_message = local.other_case_type_messages[each.key]
    }
  }
}
