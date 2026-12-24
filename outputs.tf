output "ids" {
  description = <<DESC
Map of policy name to the id Graph gave the policy, as a finished apply leaves them. It is what
sla_policy_id takes in libre-devops/xdr-automation-rules/msgraph.
DESC
  value       = { for name, r in msgraph_resource.sla_policy : name => r.id }
}

output "sla_policies" {
  description = <<DESC
Map of policy name to its id, case type, address (url) and whether it is enabled, the ids of its timers
in order with the default last, and when and by whom it was created and last changed. What comes from
Graph is known once the policy is applied. The map is as a finished apply leaves it: after one that failed,
it can name a policy that is gone, or leave out one that is still there.
DESC
  # Which policies there are comes from the resources, because in a refresh-only plan the input can have others.
  # Whether one is enabled comes from the input while the input has it: one part of a policy that is not known
  # until the apply makes the whole body unknown, and then no caller could count by it. A policy that is only
  # imported has no body and no case type of its own in the state yet.
  value = {
    for name, r in msgraph_resource.sla_policy : name => {
      id         = r.id
      case_type  = try(terraform_data.case_type[name].input, null)
      url        = r.resource_url
      enabled    = try(local.policies[name].enabled, r.body.isActive, null)
      timer_ids  = try(r.output.timer_ids, null)
      created_at = try(r.output.created_at, null)
      created_by = try(r.output.created_by, null)
      updated_at = local.updates[name].updated_at
      updated_by = local.updates[name].updated_by
    }
  }
}
