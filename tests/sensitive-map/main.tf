# Every policy in one map that is sensitive as a whole, such as a file that comes out of a vault. In a module of its
# own, because what the outputs take from such a map is sensitive too, and a root module may not show that. A sensitive
# variable makes it so, and not sensitive(), because Trivy stops with an error of its own on what sensitive() gives.
terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  # Named here although only the module uses it. A test's mock_provider is matched by this source, and
  # without it Terraform runs the real provider, signed in as whoever is at the keyboard.
  required_providers {
    msgraph = {
      source  = "Microsoft/msgraph"
      version = ">= 0.6.0, < 1.0.0"
    }
  }
}

variable "sla_policies" {
  description = "One policy."
  type        = any
  sensitive   = true
  default = {
    "Escalation" = {
      case_type     = "genericCase"
      exit_criteria = [{ property = "status", values = ["Closed"] }]
      default_timer = { breach_threshold_in_minutes = 60 }
    }
  }
}

module "xdr_case_sla_policies" {
  source = "../.."

  sla_policies = var.sla_policies
}

output "names" {
  description = "The names of the policies that the module would make."
  value       = keys(module.xdr_case_sla_policies.ids)
}
