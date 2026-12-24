# An SLA policy for Defender cases that does not say whether it is active. In an HCP Terraform or Terraform Enterprise
# policy set this checks every SLA policy a plan creates at a slaPolicies address with msgraph_resource, whichever
# module or resource block it comes from.
policy {
  required_providers {
    msgraph = {
      source  = "Microsoft/msgraph"
      version = ">= 0.6.0, < 1.0.0"
    }
  }
}

resource_policy "msgraph_resource" "case_sla_policy_says_whether_it_is_active" {
  enforcement_level = "advisory"

  # Graph takes the address in any case, with a slash in front or not.
  filter = core::startswith(core::lower(core::trimprefix(attrs.url, "/")), "security/casemanagement/casetypeconfigurations/") && core::endswith(core::lower(attrs.url), "/slapolicies")

  enforce {
    condition     = core::try(attrs.body.isActive, null) != null
    error_message = "Set isActive to true or false. Graph accepts an SLA policy without it, but from then on cannot list the tenant's SLA policies until that one is deleted."
  }
}
