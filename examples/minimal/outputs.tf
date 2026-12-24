output "ids" {
  description = "Map of policy name to the id Graph gave the policy."
  value       = module.xdr_case_sla_policies.ids
}

output "sla_policies" {
  description = "Each policy, with its address, its timers' ids and what Graph reports of it."
  value       = module.xdr_case_sla_policies.sla_policies
}
