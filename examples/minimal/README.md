<!--
  Header for the minimal example README. Edit this file, then run `just docs`
  (or ./Sort-LdoTerraform.ps1 -IncludeExamples) to regenerate the section between the markers.
  The example's main.tf is embedded into the README automatically (see .terraform-docs.yml).
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="200">
    </picture>
  </a>
</div>

# Minimal example

One YAML file, [`sla/incidents.yaml`](./sla/incidents.yaml), read with `yamldecode`: a policy for high
severity incidents that warns after four hours, is breached after eight, and ends when the incident is
closed.

Runs as a service principal with Microsoft Graph's `CaseManagement.ConfigManage.All`. The
policy times the incidents in your tenant, and destroying the example deletes it.

To try it with local state, copy `backend_override.tf.example` to `backend_override.tf`, then run `terraform init`
and `terraform plan`. A plan changes nothing.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

`sla/incidents.yaml`

```yaml
# yaml-language-server: $schema=../../../schema/sla-policies.schema.json
sla_policies:
  High severity incident response:
    case_type: incidentCase
    description: Time to close a high severity incident.
    set_criteria:
      - property: severity
        values: [High]
    exit_criteria:
      - property: status
        values: [Closed]
    default_timer:
      warning_threshold_in_minutes: 240
      breach_threshold_in_minutes: 480
```

`main.tf`

```hcl
# The YAML uses the module's input names, so it passes straight in.
module "xdr_case_sla_policies" {
  source = "../.."

  sla_policies = yamldecode(file("${path.module}/sla/incidents.yaml")).sla_policies
}
```

## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_msgraph"></a> [msgraph](#requirement\_msgraph) | >= 0.6.0, < 1.0.0 |

## Providers

No providers.

## Modules

| Name | Source | Version |
| ---- | ------ | ------- |
| <a name="module_xdr_case_sla_policies"></a> [xdr\_case\_sla\_policies](#module\_xdr\_case\_sla\_policies) | ../.. | n/a |

## Resources

No resources.

## Inputs

No inputs.

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of policy name to the id Graph gave the policy. |
| <a name="output_sla_policies"></a> [sla\_policies](#output\_sla\_policies) | Each policy, with its address, its timers' ids and what Graph reports of it. |
<!-- END_TF_DOCS -->
