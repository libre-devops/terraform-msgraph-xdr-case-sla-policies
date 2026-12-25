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
| [`detection-engineering.yaml`](./sla/detection-engineering.yaml) | Detection change | Generic cases with a tag, and one time for them all |

The tags are examples. Use the ones your analysts put on cases. If they close cases with a status of your own,
add its id beside `Closed`. `GET security/caseManagement/caseTypeConfigurations/{case type}/statuses` lists them.

Runs as a service principal with Microsoft Graph's `CaseManagement.ConfigManage.All`. The
policies time the cases in your tenant, and destroying the example deletes them.

To try it with local state, copy `backend_override.tf.example` to `backend_override.tf`, then run `terraform init`
and `terraform plan`. A plan changes nothing.

[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
