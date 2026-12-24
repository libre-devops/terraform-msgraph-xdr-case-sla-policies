<!--
  Header for the complete example README. Edit this file, then run `just docs`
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

# Complete example

Four policies written in YAML, with a file per team in [`sla/`](./sla). Adding a team is adding a file.
Terraform reads the folder with `yamldecode` and passes it to the module, and the same name in two files
fails the plan.

| File | Policy | What it shows |
| ---- | ------ | ------------- |
| [`incident-response.yaml`](./sla/incident-response.yaml) | Incident resolution by severity | Every incident, with a timer by severity and a tag that stops the time |
| | Incident pick-up | High severity incidents only, until an analyst takes one or it is closed |
| [`threat-hunting.yaml`](./sla/threat-hunting.yaml) | Threat hunt request | Generic cases with a tag, and a shorter timer for one of two reasons |
| [`detection-engineering.yaml`](./sla/detection-engineering.yaml) | Detection change | A policy that is not enabled yet |

The tags are examples. Use the ones your analysts put on cases. If they close cases with a status of your own,
add it beside `Closed`. `GET security/caseManagement/caseTypeConfigurations/{case type}/statuses` lists them.

Runs as a service principal with Microsoft Graph's `CaseManagement.ConfigManage.All`. The
policies that are enabled time the cases in your tenant, and destroying the example deletes all four.

To try it with local state, copy `backend_override.tf.example` to `backend_override.tf`, then run `terraform init`
and `terraform plan`. A plan changes nothing.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)

<!-- BEGIN_TF_DOCS -->
## Example configuration

`sla/incident-response.yaml`

```yaml
# yaml-language-server: $schema=../../../schema/sla-policies.schema.json
sla_policies:
  # Every incident, timed by its severity: the first timer whose filters match.
  Incident resolution by severity:
    case_type: incidentCase
    description: Time to close an incident, by severity.
    exit_criteria:
      - property: status
        values: [Closed]
    # The time stops while an incident has this tag.
    pause_criteria:
      - property: tags
        values: [Awaiting user]
    # An incident whose severity changes takes the other limit, and keeps the time that has passed.
    reset_time_on_recalculation: false
    timers:
      - filters:
          - property: severity
            values: [High]
        warning_threshold_in_minutes: 180
        breach_threshold_in_minutes: 240
      - filters:
          - property: severity
            values: [Medium]
        warning_threshold_in_minutes: 1080
        breach_threshold_in_minutes: 1440
    default_timer:
      breach_threshold_in_minutes: 4320

  # Ends when somebody takes the incident, so it times the wait and not the work.
  Incident pick-up:
    case_type: incidentCase
    description: Time until an analyst takes a high severity incident.
    set_criteria:
      - property: severity
        values: [High]
    exit_criteria:
      - any:
          - property: assignedTo
            operator: isNotEmpty
          - property: status
            values: [Closed]
    default_timer:
      warning_threshold_in_minutes: 10
      breach_threshold_in_minutes: 15
```

`sla/threat-hunting.yaml`

```yaml
# yaml-language-server: $schema=../../../schema/sla-policies.schema.json
sla_policies:
  Threat hunt request:
    case_type: genericCase
    description: Time to answer a request for a threat hunt.
    set_criteria:
      - property: tags
        values: [Hunting request]
    exit_criteria:
      - property: status
        values: [Closed]
    # A request that comes to match the other timer starts from zero.
    reset_time_on_recalculation: true
    timers:
      # Either is enough: an urgent request, or one from an executive.
      - filters:
          - any:
              - property: priority
                values: [High]
              - property: tags
                values: [Executive]
        warning_threshold_in_minutes: 360
        breach_threshold_in_minutes: 480
    default_timer:
      warning_threshold_in_minutes: 2160
      breach_threshold_in_minutes: 2880
```

`sla/detection-engineering.yaml`

```yaml
# yaml-language-server: $schema=../../../schema/sla-policies.schema.json
sla_policies:
  # Written and reviewed, and not in use yet: delete the enabled line to turn it on.
  Detection change:
    case_type: genericCase
    description: Time to finish a requested change to a detection.
    enabled: false
    set_criteria:
      - property: tags
        values: [Detection change]
    exit_criteria:
      - property: status
        values: [Closed]
    default_timer:
      breach_threshold_in_minutes: 7200
```

`main.tf`

```hcl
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
