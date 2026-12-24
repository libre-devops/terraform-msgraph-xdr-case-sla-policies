# A policy with a description, a value and a custom field that come from another resource in the same
# run, so nobody knows them at plan. terraform_data stands in for whatever makes them.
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

variable "analyst" {
  description = "The user the policy is for."
  type        = string
}

variable "field_id" {
  description = "The custom field the policy looks at."
  type        = string
}

resource "terraform_data" "made_in_the_same_run" {
  input = { analyst = var.analyst, field_id = var.field_id }
}

module "xdr_case_sla_policies" {
  source = "../.."

  sla_policies = {
    "Escalation" = {
      case_type   = "genericCase"
      description = terraform_data.made_in_the_same_run.output.analyst # as it is: Terraform knows that a template is not null
      set_criteria = [
        { property = "assignedTo", values = [terraform_data.made_in_the_same_run.output.analyst] },
        { property = "customFields.${terraform_data.made_in_the_same_run.output.field_id}", operator = "anyOf", values = ["Escalated"] },
      ]
      exit_criteria = [{ property = "status", values = ["Closed"] }]
      timers = [{
        filters                     = [{ property = "assignedTo", values = [terraform_data.made_in_the_same_run.output.analyst] }]
        breach_threshold_in_minutes = 30
      }]
      default_timer = { breach_threshold_in_minutes = 60 }
    }
  }
}

# What an automation rule does with a policy's id.
resource "terraform_data" "rule" {
  input = module.xdr_case_sla_policies.ids["Escalation"]
}

output "policy_id_in_the_rule" {
  description = "The policy's id, as the rule got it."
  value       = terraform_data.rule.output
}

output "sla_policies" {
  description = "The policies, as the module reports them."
  value       = module.xdr_case_sla_policies.sla_policies
}
