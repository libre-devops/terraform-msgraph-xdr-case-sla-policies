# The YAML uses the module's input names, so it passes straight in.
module "xdr_case_sla_policies" {
  source = "../.."

  sla_policies = yamldecode(file("${path.module}/sla/incidents.yaml")).sla_policies
}
