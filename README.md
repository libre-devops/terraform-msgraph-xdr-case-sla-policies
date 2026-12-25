<!--
  Keep the title and badges OUTSIDE the centered <div>: the Terraform Registry's markdown renderer
  does not parse markdown inside an HTML block, so a # heading or [![badge]] in the div renders as
  literal text on the registry. Only the logo (HTML) goes in the div.
-->
<div align="center">
  <a href="https://libredevops.org">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://libredevops.org/assets/libre-devops-white.png">
      <img alt="Libre DevOps" src="https://libredevops.org/assets/libre-devops-black.png" width="300">
    </picture>
  </a>
</div>

# Terraform MSGraph XDR Case SLA Policies

**Service-level agreements on Microsoft Defender cases as code**: which cases a policy covers, when
it ends or pauses, and how long before a warning and a breach, through the Microsoft Graph beta
[`slaPolicies`](https://learn.microsoft.com/en-us/graph/api/resources/security-casemanagement-slapolicydefinition?view=graph-rest-beta)
API with the [Microsoft/msgraph](https://registry.terraform.io/providers/Microsoft/msgraph/latest)
provider.

[![CI](https://github.com/libre-devops/terraform-msgraph-xdr-case-sla-policies/actions/workflows/ci.yml/badge.svg)](https://github.com/libre-devops/terraform-msgraph-xdr-case-sla-policies/actions/workflows/ci.yml)
[![Release](https://img.shields.io/github/v/release/libre-devops/terraform-msgraph-xdr-case-sla-policies?sort=semver&label=release)](https://github.com/libre-devops/terraform-msgraph-xdr-case-sla-policies/releases/latest)
[![Terraform Registry](https://img.shields.io/badge/registry-libre--devops-7B42BC?logo=terraform&logoColor=white)](https://registry.terraform.io/namespaces/libre-devops)
[![License](https://img.shields.io/github/license/libre-devops/terraform-msgraph-xdr-case-sla-policies)](./LICENSE)

---

## Overview

An SLA policy sets how long the cases of one type may take in the Microsoft Defender portal: incidents
(`incidentCase`), generic cases (`genericCase`) or exposure cases (`exposureCase`). It gives each case it covers a time
until a warning and a time until a breach. A case can be under several policies at once, and has a status for each.

| Input | What it decides | When it is left out | In Graph |
| ----- | --------------- | ------------------- | -------- |
| The key of a policy | Its name in the portal | | `displayName` |
| `case_type` | The type of case the policy is for | It is required | In the address |
| `description` | What the policy is for, in words | It has none | `description` |
| `set_criteria` | Which cases of that type the policy covers. The time [starts when a case meets them](https://learn.microsoft.com/en-us/defender-xdr/case-sla-policies#sla-policy-criteria) | It covers them all | `setCriteria` |
| `exit_criteria` | When the policy ends for a case | It is required | `exitCriteria` |
| `pause_criteria` | When the time stops, for as long as a case matches | The time never stops | `pauseCriteria` |
| `timers` | Minutes to a warning and to a breach, for some of the cases. Timers are tried in order, and the first whose filters match a case is the one that counts | `default_timer` counts for every case | `timers`, with `order` from the position in the list |
| `default_timer` | The same for a case that no other timer matches | It is required | The last of `timers`, with `isDefault` |
| `reset_time_on_recalculation` | What happens when a case [stops matching its timer and matches another](https://learn.microsoft.com/en-us/defender-xdr/case-sla-policies#sla-timer-recalculation), as when its severity changes. It then takes that timer's limit: `false` keeps the time that has passed, `true` starts from zero | It goes on with the limit it had | `recalculateCondition` |
| `enabled` | Whether the policy is marked as active. Defender [puts an inactive one on new cases all the same](#what-the-beta-api-does) | It is active | `isActive` |

[What a policy does to a case](#what-a-policy-does-to-a-case) has the details. To have something happen when a case is
late, give the policy's id to an automation rule, as under [Acting on a breach](#acting-on-a-breach).

## Usage

The input is a map, keyed by the policy's name in the portal. Keep it in YAML and pass it in with `yamldecode`: it is
then easy to review, and a schema checks it in the editor and in CI. The YAML uses the module's own input names, so it
goes straight in.

```yaml
# sla/incidents.yaml
# yaml-language-server: $schema=https://raw.githubusercontent.com/libre-devops/terraform-msgraph-xdr-case-sla-policies/main/schema/sla-policies.schema.json
sla_policies:
  Incident resolution:
    case_type: incidentCase
    description: Time to close an incident, by severity.
    exit_criteria:
      - property: status
        values: [Closed]
    pause_criteria:
      - property: tags
        values: [Awaiting user]
    reset_time_on_recalculation: false # an incident whose severity changes takes the other limit
    timers:
      - filters:
          - property: severity
            values: [High]
        warning_threshold_in_minutes: 180
        breach_threshold_in_minutes: 240
    default_timer:
      breach_threshold_in_minutes: 1440
```

```hcl
terraform {
  required_providers {
    msgraph = {
      source  = "Microsoft/msgraph"
      version = ">= 0.6.0, < 1.0.0"
    }
  }
}

module "xdr_case_sla_policies" {
  source  = "libre-devops/xdr-case-sla-policies/msgraph"
  version = "~> 1.0"

  sla_policies = yamldecode(file("${path.module}/sla/incidents.yaml")).sla_policies
}
```

Applied as it is, this policy times every new incident in the tenant, and can change the
[due date](https://learn.microsoft.com/en-us/defender-xdr/manage-incident-cases#set-or-update-the-due-date-and-time) that an
incident shows. To try it on a few first, give it `set_criteria` that only those meet, such as a tag. `enabled: false`
does not hold it back: Defender [times new cases under an inactive policy too](#what-the-beta-api-does). Without
[a sign-in](#before-you-use-it) the plan fails with `Failed to obtain a credential`, and a `provider` block alone does
not change that.

The same module block in Terraform alone:

```hcl
module "xdr_case_sla_policies" {
  source  = "libre-devops/xdr-case-sla-policies/msgraph"
  version = "~> 1.0"

  sla_policies = {
    "Incident resolution" = {
      case_type      = "incidentCase"
      description    = "Time to close an incident, by severity."
      exit_criteria  = [{ property = "status", values = ["Closed"] }]
      pause_criteria = [{ property = "tags", values = ["Awaiting user"] }]

      reset_time_on_recalculation = false
      timers = [{
        filters                      = [{ property = "severity", values = ["High"] }]
        warning_threshold_in_minutes = 180
        breach_threshold_in_minutes  = 240
      }]
      default_timer = { breach_threshold_in_minutes = 1440 }
    }
  }
}
```

Terraform drops a key it does not know without a word, in HCL as well as in YAML. A policy with a misspelt
`set_criteria` covers every case of its type, and the plan shows no more than `setCriteria = null` under
`msgraph_update_resource.optional_parts`. [The schema](#checking-the-yaml-before-terraform) finds the misspelling in
YAML, and nothing finds it in HCL. A misspelt `case_type`, `exit_criteria` or `default_timer` is reported as missing.

### Criteria and filters

`set_criteria`, `exit_criteria`, `pause_criteria` and a timer's `filters` are written the same way: a list whose every
item must match. An item is one check, or one group. In `any` one of the group's items is enough, and in `all` every
one must match.

```yaml
set_criteria:
  - property: severity
    values: [High]
  - any:
      - property: tags # a property that holds a list is compared with anyOf unless operator is given
        values: [VIP, Executive]
      - property: assignedTo
        operator: isEmpty
```

A group holds checks. Only a group that is the single item of its list can hold other groups, and those hold checks
again. Graph takes two levels, and a list of several items is the first of them.

| Property | Operators |
| -------- | --------- |
| `status`, `priority`, `severity` (1), `classification` (1), `determination` (1) | `equals`, `notEquals`, `changed` |
| `tags`, `systemTags` (1), `categories` (1), `serviceSources` (1) | `anyOf`, `noneOf`, `contains`, `doesNotContain`, `isEmpty`, `isNotEmpty`, `changed` |
| `displayName`, `description`, `closingNotes` | `equals`, `notEquals`, `contains`, `doesNotContain`, `isEmpty`, `isNotEmpty`, `changed` |
| `assignedTo` | `equals`, `notEquals`, `isEmpty`, `isNotEmpty`, `changed` |
| `createdDateTime`, `lastModifiedDateTime` | `equals`, `isBefore`, `isAfter`, `changed` |
| `dueDateTime` | `equals`, `isBefore`, `isAfter`, `isEmpty`, `isNotEmpty`, `changed` |
| `customFields.<key>` | Those the field takes, which Graph does not list |

(1) On incident cases only.

- **The operator** is `equals` unless given, or `anyOf` for a property that holds a list. `changed`, `isEmpty` and
  `isNotEmpty` take no `values`. Every other operator needs at least one.
- **One of several `values` is enough** for `equals` and `contains`, and capitals do not matter.
- **A status is `New`, `Open` or `Closed`.** Defender knows a status only by its id, so the module sends the ids of
  these three. One that your organisation
  [added](https://learn.microsoft.com/en-us/defender-xdr/manage-case-templates#configure-custom-statuses) goes by its own id, the
  `customStatusId` in `GET security/caseManagement/caseTypeConfigurations/{case type}/statuses`. If analysts close cases
  with one of those, end the policy on it too: `values: [Closed, <its id>]`.
- **`changed` is not for `exit_criteria`.** The policy ends when the property changes, and starts again from zero at the
  next change of the case, whatever that is.
- **A custom field is `customFields.<key>`.** `GET security/caseManagement/caseTypeConfigurations/{case type}/customFields`
  lists the fields of a case type, each with an id and a name. Which of the two is the key is
  [not known yet](#what-the-beta-api-does). Graph refuses a key that the case type does not have.

Both calls need the Microsoft Graph permission `CaseManagement.Read.All` or `CaseManagement.ReadWrite.All`:
`CaseManagement.ConfigManage.All`, which the module itself runs with, is not documented for
[statuses](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-list-statuses?view=graph-rest-beta#permissions)
or [custom fields](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-list-customfields?view=graph-rest-beta#permissions).

### What a policy does to a case

Seen on one tenant on 25 December 2026, on generic cases. Defender did each of these within seconds.

| What happens | What the policy does |
| ------------ | -------------------- |
| A case is made that meets `set_criteria` | It comes onto the case, and the time starts |
| A policy is made, and there are open cases for it already | It comes onto such a case when somebody changes the case, or when a warning or a breach of another policy on it is due. The time starts then, not when the case was made |
| A case meets `set_criteria` later on | The time starts then |
| A case stops meeting `set_criteria` | It stays on the case, and the time goes on |
| Several timers match | The first in the list counts, even if a later one is shorter |
| A case meets `pause_criteria` | It is `Paused`, and the breach comes later by the length of the pause |
| A case is closed, and `exit_criteria` do not look for that | It goes on. The warning and the breach still come |
| A case meets `exit_criteria` | It is `CompletedMet`, or `CompletedBreached` after a breach. The next change of a case that was late turns that into `CompletedMet` |
| A case stops meeting `exit_criteria` | It starts again from zero |
| A case comes to a timer that it is late for already, with `reset_time_on_recalculation: false` | It is `Breached` at once |
| Its timers are changed | A case that has the policy keeps the old warning and breach. A case that gets it afterwards has the new ones |
| It is deleted | It goes from a case at Defender's next look at that case, without a completed status |

- A warning is counted from the start, not back from the breach. 180 and 240 minutes are three and four hours after it.
- `changed` in `set_criteria` is met by a change, and not by a new case.

### Acting on a breach

[`xdr-automation-rules/msgraph`](https://registry.terraform.io/modules/libre-devops/xdr-automation-rules/msgraph/latest)
takes a policy's id as `sla_policy_id`. This rule emails the duty manager when an incident breaches the policy above.
Whoever the incident is assigned to [gets the email too](https://learn.microsoft.com/en-us/defender-xdr/case-sla-policies#sla-notifications):

```hcl
module "xdr_automation_rules" {
  source  = "libre-devops/xdr-automation-rules/msgraph"
  version = "~> 1.0"

  automation_rules = {
    "Tell the duty manager about a breach" = {
      triggers_on   = "case"
      triggers_when = "updated"
      case_types    = ["Incident"]
      conditions = [{
        property      = "caseSlaPolicyDictionary"
        sla_policy_id = module.xdr_case_sla_policies.ids["Incident resolution"]
        change        = "changedTo"
        values        = ["Breached"]
      }]
      action = { send_case_email = { recipients = ["duty-manager@example.com"] } }
    }
  }
}
```

Automation rules have names of their own for the case types, `Incident` for `incidentCase` and `Default` for
`genericCase`. The statuses are `Active`, `AtRisk`, `Breached`, `Paused`, `CompletedMet` for a case that was completed
in time, and `CompletedBreached` for one that was late. On generic cases a rule acted on each of these within seconds. Act
on `Breached` to catch what is late, because a late case goes on to `CompletedMet`
[at its next change](#what-a-policy-does-to-a-case).

## What the plan refuses

One plan reports every problem in every policy, with where it is and what to write instead:

- a name that is blank, longer than 150 characters, or the same as another but for its capitals
- more than 30 policies, which is [what a tenant takes](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-post-slapolicies?view=graph-rest-beta).
  The plan counts only those it is given. If others bring the tenant over 30, Graph refuses the rest during the apply
- a policy without `case_type`, `exit_criteria` or `default_timer`, and a timer without `filters` or a breach
- a `case_type` that Graph does not have
- criteria, filters or a group with nothing in them
- an item that is neither a check nor a group, or both, and a third level of groups
- a property that the case type does not have, an operator that the property does not take, and `customFields.` with
  nothing after it
- `values` that are missing, blank, or given to an operator that takes none
- `exit_criteria` that are the same as `pause_criteria` or `set_criteria`
- a time that is not a whole number of minutes, a breach under 5, a warning under 3, and a warning that is not before
  its breach
- more than 15 timers in a policy, counting `default_timer`
- a `description` longer than 5,000 characters. An emoji is one character to the plan and two to Graph, so the apply can
  still refuse a name or a description that is close to its limit
- [a policy that is for another case type](#when-the-policy-is-for-another-case-type), once nothing else is wrong

A value of the wrong kind stops Terraform before any of this. For `Closed` without its list the error names the policy
and the place. For `4h` in place of a number it says only `a number is required`, and
[the YAML check](#checking-the-yaml-before-terraform) gives the line.

A `retry_error_message_regex` is checked as well. It must not match an answer that worked: not its address, its status, or
the name of a property in it. Nor may it match a 404, which is how Graph says that a policy is gone. One that matches a
name or a text of your own still passes, and repeats the call until its timeout.

The plan warns, without failing, about:

- a property it does not know, which Graph may take by now
- a `classification`, `determination`, `priority` or `severity` that is not documented, and a `status` that is neither
  `New`, `Open` or `Closed` nor an id. Graph stores it without complaint, and the check may then never match
- a timer with the same filters as one before it, which is never used

A warning quotes the property or the value, and for a sensitive one it gives only the place.

A value that is not known until the apply, such as the name of a user made in the same run, is checked then. Until then
it can hide another mistake in the same policy, and a warning about any policy. A wrong one stops the apply before any
policy is created or changed, but a policy that the same run removes or replaces may be deleted by that time.

## Checking the YAML before Terraform

[`schema/sla-policies.schema.json`](./schema/sla-policies.schema.json) refuses a misspelt key and a wrong value, in the
editor and in CI. `terraform init` puts it in the module's folder. With [ldo](https://github.com/libre-devops/ldo-cli):

```bash
ldo yaml check sla/ --strict --schema .terraform/modules/xdr_case_sla_policies/schema/sla-policies.schema.json
```

With [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers):

```powershell
$schema = './.terraform/modules/xdr_case_sla_policies/schema/sla-policies.schema.json'
if (-not (Test-LdoYaml -Path ./sla -SchemaPath $schema -Strict -Quiet)) { throw 'The YAML does not match the schema.' }
```

`-Quiet` answers true or false. Without it `Test-LdoYaml` lists the problems, and a pipeline step still passes.

The schema and the plan have the same rules, with these differences:

- **Unknown properties.** The schema refuses one, where the plan warns. If Graph has a new property, add it to your copy
  of the schema.
- **Things left empty.** The schema refuses a key with nothing after it, an empty list of `values`, and `sla_policies`
  with no policy in it. The plan takes each as left out. So with nothing after `set_criteria:` a policy covers every
  case, and with no policy left the apply deletes them all.
- **Values that are not text.** The two tools want quotes round a number, a date, `true` or `Yes`. Terraform reads `Yes`
  without quotes as `true`, and would have Graph look for that.
- **The same name twice in one file.** Both tools report it. Terraform keeps the last without a word, and it replaces the
  first.
- **Written another way.** The schema refuses a number, `true` or `false` in quotes, another key beside `sla_policies`,
  and a name with a line break. The plan takes them.
- **Comparisons and known values.** Only the plan finds a warning that is not before its breach, names that differ only
  in their capitals, `exit_criteria` that are the same as other criteria, a timer that is never used, more than 30
  policies over several files, and a value of `classification`, `determination`, `priority`, `severity` or `status` that
  Defender may not know.
  The tools read one file at a time, so neither sees one name in two files.

## Testing a configuration that uses this module

`terraform test` can plan your configuration without a tenant, and fails on whatever the plan refuses:

```hcl
# tests/sla.tftest.hcl
mock_provider "msgraph" {}

run "plan" {
  command = plan
}
```

- **Name `Microsoft/msgraph` in `required_providers`**, as under [Usage](#usage), and also in any helper module that a
  test runs. Without it the mock does not apply, and the helper module calls Graph with your own sign-in.
- **Mock every other provider too**, with `mock_provider "azurerm" {}` for example. One that is not mocked signs in.
- **Write `command = plan` in each `run` block.** The default is `apply`.
- **A warning fails a test**, and a test cannot expect one from inside a module. So the configuration must have nothing
  that [the plan warns about](#what-the-plan-refuses).
- **A warning that the plan cannot decide fails it too.** That is so when one of these is not known until the apply: a
  property, a list of criteria, a value of `classification`, `determination`, `priority`, `severity` or `status`, and, in
  a policy with several timers, any value in a filter. Give the test that value: an `override_resource` block for the
  resource that makes it, with `override_during = plan`.

## Before you use it

- **Beta.** The API is only in Graph beta and may change. It is
  [in the global cloud only](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-post-slapolicies?view=graph-rest-beta),
  not in the US Government or China clouds.
- **Licence.** None is named for SLA policies. Case management needs a tenant that is
  [onboarded to the Defender portal and eligible](https://learn.microsoft.com/en-us/defender-xdr/siem-defender-case-management#requirements).
  SLA policies are supported in the [single-tenant portal](https://learn.microsoft.com/en-us/defender-xdr/case-sla-policies) only.
- **Run it as a service principal.** It needs the Microsoft Graph application permission
  `CaseManagement.ConfigManage.All`, with admin consent. The provider signs in from the `ARM_*` environment
  variables, or as the service principal that the Azure CLI is signed in as. To plan,
  [`CaseManagement.Read.All`](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-list-slapolicies?view=graph-rest-beta#permissions)
  should be enough. A person needs `CaseManagement.ConfigManage.All` as a delegated permission, and at least the
  [Security Administrator](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-post-slapolicies?view=graph-rest-beta#permissions)
  role in Entra ID.
- **A plan that works does not show that the identity may write policies.** A plan only reads, and for a new policy it
  calls nothing in Graph.
- **See the policies at work in the Defender portal.** They are under **Cases** > **Case management settings** >
  **Incidents** or **Generic** > [**SLA management**](https://learn.microsoft.com/en-us/defender-xdr/manage-case-templates#configure-sla-policies).
  A case, and the list of cases, show the policy, its state and the time left. The activity history of a case has every
  change of state. For reports there is a
  [`SecurityCase`](https://learn.microsoft.com/en-us/defender-xdr/case-sla-policies#report-on-sla-performance) table,
  which a tenant may not have yet.
- **Not every tenant has `exposureCase`.** Where it is missing, Graph answers `404` to a policy of that type, and the
  apply fails. The other policies are still created, but see [when Graph refuses one policy](#when-graph-refuses-one-policy).
- **The next apply undoes what somebody changed in the portal.** The plan shows it first, and that includes a part that
  was cleared, emptied or added. Look for such changes with `terraform plan -detailed-exitcode`, and not with
  `-refresh-only`, which can show a new `updated_at` straight after an apply. One is not noticed: a reset that was
  emptied while `reset_time_on_recalculation` is `false`.
- **Exit criteria that were the pause criteria can take two applies.** When the old pause or set criteria are taken out
  and nothing takes their place, the new exit criteria are sent first, and Graph refuses the two being the same. Take
  the old ones out first, and change `exit_criteria` in the next apply. With other criteria in their place one apply is
  enough. If somebody made such a change in the portal, every apply fails. Then set
  `exit_criteria` to what the portal has, apply, set it back, and apply again.
- **A resource with `create_before_destroy` can read neither `ids` nor `sla_policies`.** It must not name the module in
  `depends_on` either. Terraform gives that setting to everything such a resource depends on, so a
  policy that has to be replaced is then created before the old one is deleted. For a new `case_type`, or a name that
  changes only in its capitals, Graph answers `409` and the old policy stays. To go on, keep that resource and take
  only the setting away from it. After a new `case_type`, [replace the policy](#when-the-policy-is-for-another-case-type)
  then. After a new name, put the old one back and apply, and rename the policy after that.
- **Destroy deletes the policies**, and leaves nothing of the module's in the tenant but a policy that
  [an apply never stored](#taking-over-a-policy-that-is-already-there). To remove one, take it out of the
  configuration and apply. With `-target`, name
  `module.xdr_case_sla_policies.msgraph_resource.sla_policy["Incident resolution"]`, and take the policy out of the
  configuration before the next apply, or that apply makes it again. With `msgraph_update_resource.optional_parts` in
  its place Terraform reports success and deletes nothing, and with `terraform_data.case_type` it deletes every policy.
- **State** holds the policies as written, sensitive values too, and the object id of whoever created and last changed
  each one.

## Managing policies

### What is sent to Graph

A plan shows three resources for each policy: `terraform_data.case_type`, `msgraph_resource.sla_policy`, which is the
policy, and `msgraph_update_resource.optional_parts`, which is the second request below. Every plan reads each policy
that is already applied, twice.

A policy is created with `POST security/caseManagement/caseTypeConfigurations/{case type}/slaPolicies`, and changed and
deleted with `PATCH` and `DELETE` on its own address. A warning that is not set and the filters of the default timer go
as `null`, and `New`, `Open` and `Closed` go as the ids of those statuses.

A second request sends `description`, `setCriteria`, `pauseCriteria` and `recalculateCondition` again, with `null` for
one that is not set. The provider does not send a value changed to null
([microsoft/terraform-provider-msgraph#170](https://github.com/microsoft/terraform-provider-msgraph/issues/170)), so one
taken out of the configuration would otherwise stay in Graph.

### What a change does

| Change | What happens to the policy |
| ------ | -------------------------- |
| A new name, a new `case_type`, or a `case_type` that is not known until the apply, even if it turns out the same | It is deleted, and then another is created, with a new id. The time of every open case starts again from zero |
| Any timer, or their order | It keeps its id, and every one of its timers gets a new id. A case that it is timing keeps its old warning and breach |
| Anything else in a policy | It and its timers keep their ids |
| `timeouts`, `retry_error_message_regex`, `ignore_missing_property` or `api_version` | The second request is sent again for every policy, and changes nothing in it |

**Replacing a policy breaks what refers to it.** An automation rule that takes the id from this module's `ids` output, in
the same configuration, is changed in the same run. A rule made anywhere else still has the old id and never matches
again, so change it yourself.

### When Graph refuses one policy

Terraform's error names the policy that Graph refused to create or change. For a delete it gives only the id, and the
`Destroying...` line with that id has the name. More than that policy can be waiting:

| Graph refuses | What waits, in that apply and every later one | What to do |
| ------------- | --------------------------------------------- | ---------- |
| To create or change a policy | Clearing. A description, criteria or a reset taken out of another policy stays in Graph. The other changes and the other new policies arrive | Correct the policy or take it out of the configuration, and apply again |
| To delete a policy | Every policy that is new, changed or being replaced. One that is being replaced is deleted already | After a `404` the policy is gone already, so apply again. Otherwise put it back into the configuration, and apply again. The rest then arrives |

### Moving a policy to another use of the module

Nothing orders two uses of the module in one configuration. When a policy goes from one to the other, the new one can
be sent before the old one is deleted. Graph then answers `409`, and the policy is missing until the next apply. With a
`moved` block for each of its three resources nothing is sent, and the policy keeps its id and its timers. Write all
three. Without the one for `sla_policy` the policy is deleted and made again, with a new id, and the apply ends in an
error:

```hcl
moved {
  from = module.xdr_case_sla_policies.terraform_data.case_type["Hunting request"]
  to   = module.hunting_sla_policies.terraform_data.case_type["Hunting request"]
}

moved {
  from = module.xdr_case_sla_policies.msgraph_resource.sla_policy["Hunting request"]
  to   = module.hunting_sla_policies.msgraph_resource.sla_policy["Hunting request"]
}

moved {
  from = module.xdr_case_sla_policies.msgraph_update_resource.optional_parts["Hunting request"]
  to   = module.hunting_sla_policies.msgraph_update_resource.optional_parts["Hunting request"]
}
```

### Taking over a policy that is already there

Graph takes a name once in the tenant, on any case type and in any capitals, and answers `409` to a second policy with
it. The policy that has the name can be from the same apply: when Graph makes one and its answer is lost, the provider
sends the request again. It can also be from an apply that was cancelled or ran out of its `create` timeout, because the
provider waits about ten seconds after Graph has made a policy before it stores it. `terraform destroy` leaves such a
policy. To manage the policy that is there, import it, and give its name exactly as the portal has it:

```hcl
import {
  to = module.xdr_case_sla_policies.msgraph_resource.sla_policy["Incident resolution"]
  id = "/security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies/<policy id>?api-version=beta"
}
```

- **Compare it with your YAML before the first apply.** That apply replaces everything in the policy, and the plan does
  not show what is there now. `GET security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies` lists the
  policies with their ids, criteria and timers.
- The policy keeps its id, and its timers get new ones. `case_type` has to be the type in the import's address.
- **When Graph refuses that apply, the policy is in the state all the same**, under the name you gave it. A name that
  is not exactly the portal's is refused with `SLA policy display name cannot be changed`. Before you correct the name,
  or give the import up, take the policy out of the state. Otherwise the next apply deletes it in the tenant:

  ```shell
  terraform state rm 'module.xdr_case_sla_policies.msgraph_resource.sla_policy["<the name you gave>"]'
  ```

### When the policy is for another case type

Graph cannot move a policy to another case type. After an import, or after an apply that failed, the policy that
Terraform has may not be for the `case_type` in the configuration. The plan then refuses it, and there are two ways on.

To keep the policy, give it the `case_type` it has, which the error names, and read the next plan. If that plan would
replace the policy, or says `this will destroy the imported resource`, do not apply it: an apply that failed has stored
the other case type. Take that out of the state, and plan again:

```shell
terraform state rm 'module.xdr_case_sla_policies.terraform_data.case_type["Incident resolution"]'
```

To delete the policy, and have one for the `case_type` in the configuration:

```shell
terraform apply -replace='module.xdr_case_sla_policies.msgraph_resource.sla_policy["Incident resolution"]'
```

Windows PowerShell 5.1 drops the inner quotes of an address. There, write each one as `\"`.

## What the beta API does

Seen on one tenant on 24 and 25 December 2026, signed in as an application, by calling Graph directly and by running this
module and both examples. Any of it may change without notice.

| What Graph does | What you would see | What the module does |
| --------------- | ------------------ | -------------------- |
| Refuses a policy without exit criteria, which are [documented](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-post-slapolicies?view=graph-rest-beta) as optional | `400 ExitCriteria is required` | Fails the plan |
| Refuses exit criteria that are the same as the pause or the set criteria, a warning under 3 minutes and a breach under 5 | `400 ... cannot be identical`, or `400 ... must be at least` | Fails the plan |
| Refuses a new `displayName` | `400` | Replaces the policy |
| Takes a name once in the tenant, in any capitals and on any case type | `409` | Deletes a policy before it creates its replacement |
| Accepts a policy without `isActive`, and from then on breaks off every list of the policies part-way, until that policy is deleted | A list that is not valid JSON | Always sends `isActive` |
| Accepts a status, a priority or a severity that does not exist | A check that never matches | Warns |
| Accepts the name of a status, which is how the [documented example](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-post-slapolicies?view=graph-rest-beta#examples) has it, and matches only the id | A policy that goes on after the case is closed | Sends the ids of `New`, `Open` and `Closed` |
| Keeps `isActive: false`, and Defender puts the policy on new cases all the same, although it is [documented](https://learn.microsoft.com/en-us/graph/api/resources/security-casemanagement-slapolicydefinition?view=graph-rest-beta#properties) to leave them out. It did so eleven minutes after the change, and with a policy made that way | Cases timed by a policy with `enabled: false` | Sends `enabled` as it is. To stop a policy, take it out or narrow its `set_criteria` |
| Accepts filters on the default timer, and ignores them | No error, and cases that get a time they were not meant to have | Sends `null` for them, so the plan shows any that were added |
| Gives every timer a new id when `timers` is sent without their ids | Timer ids that change with an unrelated edit | Sends `timers` only when a timer changed |
| Returns `@odata.type` for a group that is inside another, and not for the outer one, whichever was sent | A change on every plan | Sends the type for the inner ones only |

Not tested on a live tenant yet:

- A policy at work on an incident. [What a policy does to a case](#what-a-policy-does-to-a-case) was seen on generic
  cases. Both case types have the same three statuses, with the same ids.
- Whether a policy changes the due date of a case that has one. It set none on a case without one.
- The limit of 30 policies, a plan with `CaseManagement.Read.All` alone, and signing in as a person.
- Whether `priority` matches incident cases. Graph takes it for them, and the
  [documented example](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-post-slapolicies?view=graph-rest-beta#examples)
  uses it. An [incident case](https://learn.microsoft.com/en-us/graph/api/resources/security-casemanagement-incidentcase?view=graph-rest-beta)
  has a `severity` and a `priorityScore`, and no `priority`, so the examples here use `severity`.
- Whether a check for `Closed` also matches a case in a status that was added under it.
- Which of the two a custom field goes by, its id or its name. The tenant had none to ask about. A case itself takes
  [the name](https://learn.microsoft.com/en-us/graph/api/security-casemanagement-casetypeconfiguration-list-customfields?view=graph-rest-beta).
- The operators and the form of the values that custom fields take. `dueDateTime` and `createdDateTime` take a time like
  `2027-03-03T04:04:04Z`.
- What several `values` mean for `notEquals` and `doesNotContain`. A check for each leaves no doubt.
- Exposure cases, and which properties they have.

## Examples

- [`examples/minimal`](./examples/minimal): one YAML file with one policy. High severity incidents, a warning after four
  hours, a breach after eight.
- [`examples/complete`](./examples/complete): four policies from a folder of YAML, a file per team: timers by severity, a
  wait for an analyst, a pause, a group, and one time for every case with a tag.

An example's policies are as real as your own. They time the cases in your tenant, and destroying the example deletes
them.

## Terraform policy

[`policies`](./policies) holds [Terraform policies](https://developer.hashicorp.com/terraform/policy) for
the resources this module manages. In an HCP Terraform or Terraform Enterprise policy set they check
every plan, whichever module or resource block a resource comes from.

| Policy | Resource | What it asks for |
|--------|----------|------------------|
| `case_sla_policy_says_whether_it_is_active` | `msgraph_resource` | Set `isActive` to true or false. Graph accepts an SLA policy without it, but from then on cannot list the tenant's SLA policies until that one is deleted. |

They warn and never stop a run, and the module works the same without them. To use them, copy the
folder at a release tag into the repository behind your policy set, and raise `enforcement_level` on
the ones that should stop a run. They need Terraform 1.17 or later. `just policy` checks them with
[`tfpolicy`](https://developer.hashicorp.com/terraform/policy/install), and the
[Terraform policy standards](https://libredevops.org/docs/documents/terraform-policy-standards) say how
they are written.

## Developing

Local work needs **PowerShell 7+** and **[`just`](https://github.com/casey/just)**, because the recipes
wrap the [LibreDevOpsHelpers](https://www.powershellgallery.com/packages/LibreDevOpsHelpers)
PowerShell module (the same engine the `libre-devops/terraform-azure` action runs in CI). Install
just with `brew install just` or `uv tool install rust-just`.

Run `just` to list recipes: `just update-ldo-pwsh` (install or force-update LibreDevOpsHelpers from
PSGallery), `just validate`, `just scan` (Trivy only), `just pwsh-analyze` (PSScriptAnalyzer only),
`just schema-coverage` (every provider argument and block exposed; needs uv), `just plan`,
`just apply`, `just destroy`, `just e2e`, `just test`, `just yaml` (the YAML files against the schema
with both tools, as CI does on Linux and Windows; needs uv), `just policy` (the Terraform policies and
their tests; needs tfpolicy), and `just docs`. Releasing is also `just`:
`just increment-release [patch|minor|major]` bumps, tags, and publishes a GitHub release, and the
Terraform Registry picks up the tag.

## Security scan exceptions

This module is scanned with [Trivy](https://github.com/aquasecurity/trivy); HIGH and CRITICAL
findings fail the build. Any waiver is a deliberate, reviewed decision, never a way to quiet a
finding that should be fixed. Waivers live in [`.trivyignore.yaml`](./.trivyignore.yaml) (the
machine-applied source of truth, passed to Trivy with `--ignorefile`) and are mirrored in the table
below so the reason is auditable.

| Trivy ID | Resource | Finding | Justification |
|----------|----------|---------|---------------|
| _None_   |          |         |               |

To add an exception: add an entry to `.trivyignore.yaml` (`id`, optional `paths` to scope it, and a
`statement` recording why), then add a matching row here. Both the file and this table are reviewed
in the pull request.

## Reference

The Requirements, Providers, Inputs, Outputs, and Resources below are generated by `terraform-docs`.

<!-- BEGIN_TF_DOCS -->
## Requirements

| Name | Version |
| ---- | ------- |
| <a name="requirement_terraform"></a> [terraform](#requirement\_terraform) | >= 1.17.0, < 2.0.0 |
| <a name="requirement_msgraph"></a> [msgraph](#requirement\_msgraph) | >= 0.6.0, < 1.0.0 |

## Providers

| Name | Version |
| ---- | ------- |
| <a name="provider_msgraph"></a> [msgraph](#provider\_msgraph) | >= 0.6.0, < 1.0.0 |
| <a name="provider_terraform"></a> [terraform](#provider\_terraform) | n/a |

## Modules

No modules.

## Resources

| Name | Type |
| ---- | ---- |
| [msgraph_resource.sla_policy](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/resources/resource) | resource |
| [msgraph_update_resource.optional_parts](https://registry.terraform.io/providers/Microsoft/msgraph/latest/docs/resources/update_resource) | resource |
| [terraform_data.case_type](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |
| [terraform_data.guard](https://registry.terraform.io/providers/hashicorp/terraform/latest/docs/resources/data) | resource |

## Inputs

| Name | Description | Type | Default | Required |
| ---- | ----------- | ---- | ------- | :------: |
| <a name="input_api_version"></a> [api\_version](#input\_api\_version) | Microsoft Graph API version for every call. SLA policies are beta only, so the default is beta; move<br/>to v1.0 when Microsoft promotes the API. Changing it replaces no policy. | `string` | `"beta"` | no |
| <a name="input_ignore_missing_property"></a> [ignore\_missing\_property](#input\_ignore\_missing\_property) | Whether a property this module sends, and Graph returns empty or leaves out, counts as unchanged. With<br/>true, a plan does not show a part of a policy that someone cleared in the portal. Set true only if Graph<br/>leaves out something it was sent, which with false shows a change on every plan. | `bool` | `false` | no |
| <a name="input_retry_error_message_regex"></a> [retry\_error\_message\_regex](#input\_retry\_error\_message\_regex) | Regular expressions for answers from Graph to retry on, beyond the errors the provider always retries<br/>(408, 429 and 5xx). Null or an empty list retries only those. The provider tests them against every answer,<br/>one that worked included, with its address and body, so match the words of one error. A 404 cannot be one: it<br/>is how Graph says that a policy is gone. They are used for the update that sets or clears a policy's optional<br/>parts, and for its reads. The calls that create, change and delete a policy are not retried on these. | `list(string)` | `null` | no |
| <a name="input_sla_policies"></a> [sla\_policies](#input\_sla\_policies) | SLA policies, keyed by display name. A name is unique in the tenant, ignoring capitals, and has 150<br/>characters at most. A new name or a new case\_type deletes the policy and creates another, with a new<br/>id.<br/><br/>Every policy needs case\_type, exit\_criteria and default\_timer. The type has them as optional so that one<br/>plan can name everything that is missing. Terraform drops a key it does not know without a word, so check<br/>the spelling: a misspelt set\_criteria covers every case of the type.<br/><br/>- case\_type: the cases the policy is for: incidentCase, genericCase or exposureCase. Not every tenant<br/>  has exposureCase.<br/>- description: up to 5,000 characters.<br/>- enabled: false marks the policy as inactive. Defender was seen to put an inactive policy on new<br/>  cases all the same, so to keep one off them, take it out or narrow its set\_criteria.<br/>- set\_criteria: which cases the policy covers. The time starts when a case meets them. Default every<br/>  case of the type.<br/>- exit\_criteria: when the policy ends for a case.<br/>- pause\_criteria: the time stops while a case matches these. Default it never stops.<br/>- reset\_time\_on\_recalculation: what happens when a case stops matching its timer and matches another of<br/>  the policy, as when its severity changes. It then takes that timer's limit: false keeps the time that<br/>  has passed, true starts from zero. Left out, it goes on with the limit it had.<br/>- timers: thresholds for some of the cases, up to 14 timers, each with filters. They are tried in order,<br/>  and the first whose filters match a case times it.<br/>- default\_timer: thresholds for a case no other timer matches.<br/><br/>Every timer needs breach\_threshold\_in\_minutes, a whole number, 5 or more. warning\_threshold\_in\_minutes is<br/>3 or more and comes before the breach; leave it out for no warning.<br/><br/>Criteria and filters are lists whose every item must match. An item is one check, or one group: any,<br/>where one of its items is enough, or all, where every one must match. A group holds checks. It can<br/>also hold groups when it is the only item of its list, because Graph takes two levels.<br/>A check has a property, an operator (default equals, or anyOf for a property that holds a list) and<br/>values to compare with, which changed, isEmpty and isNotEmpty do not take. One matching value is enough.<br/>A status is New, Open or Closed, which are sent as their ids, or the id of one that the tenant has added.<br/>A custom field is customFields.<key>. | <pre>map(object({<br/>    case_type   = optional(string)<br/>    description = optional(string)<br/>    enabled     = optional(bool, true)<br/>    # Terraform has no recursive types, so the levels are written out: an item, an item in its group,<br/>    # and an item in a group in that. What a group holds below that is only counted, to refuse it.<br/>    set_criteria = optional(list(object({<br/>      property = optional(string), operator = optional(string), values = optional(list(string))<br/>      any = optional(list(object({<br/>        property = optional(string), operator = optional(string), values = optional(list(string))<br/>        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>      })))<br/>      all = optional(list(object({<br/>        property = optional(string), operator = optional(string), values = optional(list(string))<br/>        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>      })))<br/>    })))<br/>    exit_criteria = optional(list(object({<br/>      property = optional(string), operator = optional(string), values = optional(list(string))<br/>      any = optional(list(object({<br/>        property = optional(string), operator = optional(string), values = optional(list(string))<br/>        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>      })))<br/>      all = optional(list(object({<br/>        property = optional(string), operator = optional(string), values = optional(list(string))<br/>        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>      })))<br/>    })))<br/>    pause_criteria = optional(list(object({<br/>      property = optional(string), operator = optional(string), values = optional(list(string))<br/>      any = optional(list(object({<br/>        property = optional(string), operator = optional(string), values = optional(list(string))<br/>        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>      })))<br/>      all = optional(list(object({<br/>        property = optional(string), operator = optional(string), values = optional(list(string))<br/>        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>      })))<br/>    })))<br/>    reset_time_on_recalculation = optional(bool)<br/>    timers = optional(list(object({<br/>      filters = optional(list(object({<br/>        property = optional(string), operator = optional(string), values = optional(list(string))<br/>        any = optional(list(object({<br/>          property = optional(string), operator = optional(string), values = optional(list(string))<br/>          any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>          all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        })))<br/>        all = optional(list(object({<br/>          property = optional(string), operator = optional(string), values = optional(list(string))<br/>          any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>          all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))<br/>        })))<br/>      })))<br/>      breach_threshold_in_minutes  = optional(number)<br/>      warning_threshold_in_minutes = optional(number)<br/>    })), [])<br/>    default_timer = optional(object({<br/>      breach_threshold_in_minutes  = optional(number)<br/>      warning_threshold_in_minutes = optional(number)<br/>    }))<br/>  }))</pre> | `{}` | no |
| <a name="input_timeouts"></a> [timeouts](#input\_timeouts) | Timeouts for each policy's create, read, update and delete, as Go durations such as 5m. Unset keys use<br/>the provider's defaults. Give create and update a minute or more: the provider waits about ten seconds after<br/>each before it stores the result. A plan reads each policy with the read timeout of the last apply: if that<br/>proves too short, set a longer one and run terraform apply -refresh=false once. | <pre>object({<br/>    create = optional(string)<br/>    delete = optional(string)<br/>    read   = optional(string)<br/>    update = optional(string)<br/>  })</pre> | `{}` | no |

## Outputs

| Name | Description |
| ---- | ----------- |
| <a name="output_ids"></a> [ids](#output\_ids) | Map of policy name to the id Graph gave the policy, as a finished apply leaves them. It is what<br/>sla\_policy\_id takes in libre-devops/xdr-automation-rules/msgraph. |
| <a name="output_sla_policies"></a> [sla\_policies](#output\_sla\_policies) | Map of policy name to its id, case type, address (url) and whether it is enabled, the ids of its timers<br/>in order with the default last, and when and by whom it was created and last changed. What comes from<br/>Graph is known once the policy is applied. The map is as a finished apply leaves it: after one that failed,<br/>it can name a policy that is gone, or leave out one that is still there. |
<!-- END_TF_DOCS -->
