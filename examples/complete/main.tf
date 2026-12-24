locals {
  files = [for f in fileset("${path.module}/sla", "**/*.{yaml,yml}") : yamldecode(file("${path.module}/sla/${f}"))]

  # Every file's policies in one map. The same name in two files fails the plan, where merge() would
  # quietly keep the last.
  sla_policies = {
    for entry in flatten([
      for f in local.files : [for name, policy in f.sla_policies : { name = name, policy = policy }]
    ]) : entry.name => entry.policy
  }
}

# The YAML uses the module's input names, so it passes straight in.
module "xdr_case_sla_policies" {
  source = "../.."

  sla_policies = local.sla_policies
}
