# -------------------------------------------------------------------------------------------------
# From input to request body: lay the items of every criteria list out flat, build the blocks Graph
# takes from them, and check each field against what Graph accepts. Every problem in a policy goes into
# two lists of its own, which main.tf fails the plan on, so one run shows the problems of them all.
#
# Everything here is kept policy by policy. Terraform cannot read a map or a list while one test in it
# is not known, and hides all of it when one test is sensitive, so in one map for all the policies a
# single value would decide what a plan can say about the rest. nonsensitive() is there for the same
# reason: whether something was given is no secret, but Terraform takes it for one when what was given
# holds one.
# -------------------------------------------------------------------------------------------------

# ---- what Graph accepts --------------------------------------------------------------------------
locals {
  case_types = ["incidentCase", "genericCase", "exposureCase"]

  # The schema has the same limits. The default timer counts as one of a policy's.
  limits = {
    breach_minutes     = 5
    description_length = 5000
    name_length        = 150
    policies           = 30
    timers             = 15
    warning_minutes    = 3
  }

  # Every property a check can use: its kind, which decides the operators it takes, and whether only
  # incident cases have it. Graph refuses any other, unless it is customFields.<key>.
  properties = {
    assignedTo           = { kind = "user", incident_only = false }
    categories           = { kind = "list", incident_only = true }
    classification       = { kind = "choice", incident_only = true }
    closingNotes         = { kind = "text", incident_only = false }
    createdDateTime      = { kind = "time", incident_only = false }
    description          = { kind = "text", incident_only = false }
    determination        = { kind = "choice", incident_only = true }
    displayName          = { kind = "text", incident_only = false }
    dueDateTime          = { kind = "optional_time", incident_only = false }
    lastModifiedDateTime = { kind = "time", incident_only = false }
    priority             = { kind = "choice", incident_only = false }
    serviceSources       = { kind = "list", incident_only = true }
    severity             = { kind = "choice", incident_only = true }
    status               = { kind = "choice", incident_only = false }
    systemTags           = { kind = "list", incident_only = true }
    tags                 = { kind = "list", incident_only = false }
  }

  operators_by_kind = {
    choice        = ["equals", "notEquals", "changed"]
    list          = ["anyOf", "noneOf", "contains", "doesNotContain", "isEmpty", "isNotEmpty", "changed"]
    optional_time = ["equals", "isBefore", "isAfter", "isEmpty", "isNotEmpty", "changed"]
    text          = ["equals", "notEquals", "contains", "doesNotContain", "isEmpty", "isNotEmpty", "changed"]
    time          = ["equals", "isBefore", "isAfter", "changed"]
    user          = ["equals", "notEquals", "isEmpty", "isNotEmpty", "changed"]
  }

  # What a custom field takes depends on the field, so there any operator Graph has a name for goes
  # through. No property above takes the last four.
  operators = distinct(concat(flatten(values(local.operators_by_kind)), ["changedTo", "changedFrom", "greaterThan", "lessThan"]))

  # These ask about the property alone. Every other operator compares it with values.
  valueless_operators = ["changed", "isEmpty", "isNotEmpty"]

  # What a message offers in place of a wrong operator, for each kind and for a property that is in no kind.
  operator_choices = {
    for kind, operators in merge(local.operators_by_kind, { other = local.operators }) : kind => format("%s with values, or %s without", [
      for valueless in [false, true] :
      replace(join(", ", [for operator in operators : operator if contains(local.valueless_operators, operator) == valueless]), "/, (\\w+)$/", " or $1")
    ]...)
  }

  # Defender knows a status by its id. Graph stores a name as well, and a check for that never matches, so
  # the names of these are sent as their ids. They come with Defender, and are the same for incidents and
  # generic cases. A status that the tenant has added goes by its own id.
  status_ids = tomap({
    new    = "00000000-0000-0000-0000-000000000000"
    open   = "11111111-1111-1111-1111-111111111111"
    closed = "22222222-2222-2222-2222-222222222222"
  })

  # The values that these are known to take, in any case. Graph stores any other as well, and a check
  # on one never matches, so checks.tf warns about it.
  known_values = {
    classification = ["unknown", "falsePositive", "truePositive", "informationalExpectedActivity"]
    determination = [
      "unknown", "apt", "malware", "securityPersonnel", "securityTesting", "unwantedSoftware", "other", "multiStagedAttack", "compromisedAccount",
      "phishing", "maliciousUserActivity", "notMalicious", "notEnoughDataToValidate", "confirmedActivity", "lineOfBusinessApplication",
    ]
    priority = ["veryLow", "low", "medium", "high", "critical"]
    severity = ["unknown", "informational", "low", "medium", "high"]
    status   = values(local.status_ids)
  }

  # The answers that must never be asked for again: the ones that worked, and the 404 for a policy that is gone.
  # Retried, that one stops every plan, and it goes on doing so after the expression has been taken out, because
  # the provider reads a policy with the expression that is in the state. Each answer starts a line, because that
  # is where ^ matches. The last line has the names in a policy. The values are left out, because they may not be
  # known yet.
  answers_not_to_retry = join("\n", concat(
    [
      for call in setproduct(["GET", "PATCH"], local.case_types) :
      "${call[0]} https://graph.microsoft.com/${var.api_version}/security/caseManagement/caseTypeConfigurations/${call[1]}/slaPolicies/00000000-0000-0000-0000-000000000000"
    ],
    [
      "RESPONSE 200: 200 OK",
      "RESPONSE 204: 204 No Content",
      "ERROR CODE UNAVAILABLE",
      "Response contained no body",
      "RESPONSE 404: 404 Not Found",
      "ERROR CODE: notFound",
      "{ \"error\": { \"code\": \"notFound\", \"message\": \"Not found\", \"innerError\": { \"date\": \"\", \"request-id\": \"\", \"client-request-id\": \"\" } } }",
      join(" ", [
        "@odata.context", "@odata.etag", "@odata.type", "breachThresholdInMinutes", "conditions", "createdBy", "createdDateTime", "description", "displayName",
        "exitCriteria", "filters", "id", "isActive", "isDefault", "lastModifiedBy", "lastModifiedDateTime", "logicalOperator", "operator", "order", "pauseCriteria",
        "policyTimerId", "property", "recalculateCondition", "setCriteria", "shouldResetTime", "timers", "values", "warningThresholdInMinutes",
      ]),
    ],
  ))
}

# ---- criteria ------------------------------------------------------------------------------------
locals {
  # The names of the policies, which the resources are keyed by. They are no secret, whatever else is, and
  # Terraform takes no secret as a key: without nonsensitive() a map that is sensitive as a whole fails.
  names = nonsensitive(toset(keys(var.sla_policies)))

  # An entry left empty in YAML is null. A policy, a timer or an item that is null is read as one without
  # any keys, so that it is told what it lacks like any other.
  no_policy = {
    case_type                   = null
    description                 = null
    enabled                     = true
    set_criteria                = null
    exit_criteria               = null
    pause_criteria              = null
    reset_time_on_recalculation = null
    timers                      = []
    default_timer               = null
  }
  no_timer = { filters = null, breach_threshold_in_minutes = null, warning_threshold_in_minutes = null }
  no_item  = { property = null, operator = null, values = null, any = null, all = null }

  policies     = { for name, policy in var.sla_policies : name => nonsensitive(policy == null) ? local.no_policy : policy }
  given_timers = { for name, policy in local.policies : name => [for timer in policy.timers : nonsensitive(timer == null) ? local.no_timer : timer] }

  # Every criteria list by where it is in its policy. The filters of a timer are one too.
  lists = {
    for name, policy in local.policies : name => {
      for at, items in merge(
        { for part in ["set_criteria", "exit_criteria", "pause_criteria"] : part => policy[part] },
        { for i, timer in local.given_timers[name] : "timers[${i}].filters" => timer.filters },
      ) : at => items if nonsensitive(items != null)
    }
  }

  # Every item of every list, a level at a time, because Terraform has no recursion.
  level_1 = {
    for name, lists in local.lists : name => merge([
      for at, items in lists : { for i, item in items : "${at}[${i}]" => { list = at, level = 1, item = nonsensitive(item == null) ? local.no_item : item } }
    ]...)
  }
  level_2 = {
    for name, level in local.level_1 : name => merge(flatten([
      for at, x in level : [
        for group in ["any", "all"] : { for i, item in x.item[group] : "${at}.${group}[${i}]" => { list = x.list, level = 2, item = nonsensitive(item == null) ? local.no_item : item } } if nonsensitive(x.item[group] != null)
      ]
    ])...)
  }
  level_3 = {
    for name, level in local.level_2 : name => merge(flatten([
      for at, x in level : [
        for group in ["any", "all"] : { for i, item in x.item[group] : "${at}.${group}[${i}]" => { list = x.list, level = 3, item = nonsensitive(item == null) ? local.no_item : item } } if nonsensitive(x.item[group] != null)
      ]
    ])...)
  }

  # What each item is, whatever is wrong with it. A group has its word in groups and the places of its
  # items in children, and a check has neither. parts has what makes it one or the other, so more than one
  # there is a mistake.
  items = {
    for name in keys(local.policies) : name => {
      for at, x in merge(local.level_1[name], local.level_2[name], local.level_3[name]) : at => {
        list     = x.list
        level    = x.level
        parts    = [for part in ["property", "any", "all"] : part if nonsensitive(x.item[part] != null)]
        groups   = [for group in ["any", "all"] : group if nonsensitive(x.item[group] != null)]
        children = flatten([for group in ["any", "all"] : [for i, _ in x.item[group] : "${at}.${group}[${i}]"] if nonsensitive(x.item[group] != null)])
        property = nonsensitive(x.item.property == null) ? "" : x.item.property
        operator = x.item.operator
        values   = nonsensitive(x.item.values == null) ? [] : x.item.values
      }
    }
  }

  # Each item's property in the table above, or null.
  specs = {
    for name, items in local.items : name => { for at, x in items : at => startswith(x.property, "customFields.") ? null : lookup(local.properties, x.property, null) }
  }

  # The checks, as Graph takes them.
  checks = {
    for name, items in local.items : name => {
      for at, x in items : at => {
        "@odata.type" = "#microsoft.graph.security.caseManagement.slaPolicyCondition"
        property      = x.property
        operator      = x.operator != null ? x.operator : try(local.specs[name][at].kind, "") == "list" ? "anyOf" : "equals"
        values        = x.property != "status" ? x.values : [for value in x.values : value == null ? null : lookup(local.status_ids, lower(value), value)]
      } if length(x.groups) == 0
    }
  }

  # The groups, each as a block of its checks. A group that holds another is either the root of its
  # list, which is built below, or a level too deep, which main.tf refuses. Graph gives a block that is
  # inside another back with its type, sent or not, so without it here every plan would show a change.
  blocks = {
    for name, items in local.items : name => {
      for at, x in items : at => {
        "@odata.type"   = "#microsoft.graph.security.caseManagement.slaPolicyCriteriaBlock"
        logicalOperator = x.groups[0] == "any" ? "or" : "and"
        conditions      = [for child in x.children : local.checks[name][child] if length(items[child].groups) == 0]
      } if length(x.groups) > 0 && x.level < 3
    }
  }
  conditions = { for name in keys(local.policies) : name => merge(local.checks[name], local.blocks[name]) }

  # Every list as the block at the root of its criteria. A group that is all its list holds is that
  # block, which leaves room for a group inside it. Any other list is a block that needs every item, and so
  # is one whose only item has to be split up, because it will hold several. This block goes without a type:
  # Graph takes it either way and never gives one back for it, so with one here every plan would show a
  # change.
  lone_groups = {
    for name, items in local.items : name => { for at, x in items : x.list => at if x.level == 1 && length(x.groups) > 0 && length(x.parts) == 1 && length(local.lists[name][x.list]) == 1 }
  }
  criteria = {
    for name, lists in local.lists : name => {
      for at, items in lists : at => {
        logicalOperator = try(local.blocks[name][local.lone_groups[name][at]].logicalOperator, "and")
        conditions      = [for place in try(local.items[name][local.lone_groups[name][at]].children, [for i, _ in items : "${at}[${i}]"]) : local.conditions[name][place]]
      }
    }
  }
}

# ---- bodies --------------------------------------------------------------------------------------
locals {
  # The case type in each policy's address. A policy without one is refused, but Terraform builds the address all
  # the same for a destroy and for a refresh-only plan, and stops at a null.
  address_types = { for name, policy in local.policies : name => coalesce(policy.case_type, "missing") }

  # The optional parts, null where a policy does without. msgraph_update_resource sends all four.
  optional_parts = {
    for name, policy in local.policies : name => {
      description          = policy.description
      setCriteria          = nonsensitive(policy.set_criteria == null) ? null : local.criteria[name].set_criteria
      pauseCriteria        = nonsensitive(policy.pause_criteria == null) ? null : local.criteria[name].pause_criteria
      recalculateCondition = policy.reset_time_on_recalculation == null ? null : { shouldResetTime = policy.reset_time_on_recalculation }
    }
  }

  # A warning that is not set goes out as null, and so do the filters of the default timer, which takes
  # none. One that someone adds in the portal then shows as a change.
  timers = {
    for name, policy in local.policies : name => concat(
      [
        for i, timer in local.given_timers[name] : {
          order                     = i
          isDefault                 = false
          filters                   = nonsensitive(timer.filters == null) ? null : local.criteria[name]["timers[${i}].filters"]
          breachThresholdInMinutes  = timer.breach_threshold_in_minutes
          warningThresholdInMinutes = timer.warning_threshold_in_minutes
        }
      ],
      [{
        order                     = length(policy.timers)
        isDefault                 = true
        filters                   = null
        breachThresholdInMinutes  = try(policy.default_timer.breach_threshold_in_minutes, null)
        warningThresholdInMinutes = try(policy.default_timer.warning_threshold_in_minutes, null)
      }],
    )
  }

  # The whole policy, without the optional parts it does not have, because msgraph_resource never sends
  # a null. isActive is always there: once a policy is made without it, Graph cannot list the tenant's
  # policies any more.
  bodies = {
    for name, policy in local.policies : name => merge(
      {
        displayName  = name
        isActive     = policy.enabled
        exitCriteria = nonsensitive(policy.exit_criteria == null) ? null : local.criteria[name].exit_criteria
        timers       = local.timers[name]
      },
      { for property, part in local.optional_parts[name] : property => part if nonsensitive(part != null) },
    )
  }
}

# ---- what is wrong -------------------------------------------------------------------------------
locals {
  # Names that Graph takes for one, because it ignores capitals.
  same_names = [for names in values({ for name in local.names : lower(name) => name... }) : names if length(names) > 1]

  # What is wrong between policies.
  shared_problems = sort(concat(
    [for count in [length(local.names)] : "There are ${count} policies. A tenant takes ${local.limits.policies} across its case types." if count > local.limits.policies],
    [for names in local.same_names : "These names differ only in capitals, and Graph takes them for one: ${join(", ", formatlist("\"%s\"", names))}. Keep one and rename the rest. Renaming a policy that Graph has deletes it and creates another."],
  ))

  # The thresholds of every timer by where it is, the default timer among them.
  thresholds = {
    for name, policy in local.policies : name => merge(
      { for i, timer in local.given_timers[name] : "timers[${i}]" => { breach = timer.breach_threshold_in_minutes, warning = timer.warning_threshold_in_minutes } },
      { for timer in [policy.default_timer] : "default_timer" => { breach = timer.breach_threshold_in_minutes, warning = timer.warning_threshold_in_minutes } if timer != null },
    )
  }

  # The operators each check could have.
  fitting_operators = { for name, specs in local.specs : name => { for at, spec in specs : at => spec == null ? local.operators : local.operators_by_kind[spec.kind] } }

  # What is wrong in each policy, apart from the values, sorted so that what is wrong in one place
  # stands together. None of this reads a value, a description or the key of a custom field, so one that
  # is not known until the apply hides nothing here. Whoever does what a message says is not to be refused
  # again by the next plan, so each says all that the next plan would ask of the same place.
  problems = {
    for name, policy in local.policies : name => sort(concat(
      [for text in [trimspace(name)] : "The name is blank. The key is the policy's name in the portal." if text == ""],
      [for count in [length(name)] : "The name has ${count} characters. Graph takes ${local.limits.name_length}." if count > local.limits.name_length],
      [for type in [policy.case_type] : "case_type is missing. Use incidentCase, genericCase or exposureCase." if type == null],
      [for type in [policy.case_type] : "case_type is \"${type}\". Use incidentCase, genericCase or exposureCase." if type != null && !contains(local.case_types, type)],
      [for items in [policy.exit_criteria] : "exit_criteria is missing. Say when the policy ends for a case, such as when its status is Closed." if items == null],
      [for timer in [policy.default_timer] : "default_timer is missing. Give it a breach_threshold_in_minutes. It times the cases no other timer is for." if timer == null],
      [for count in [length(policy.timers)] : "timers has ${count} timers. A policy takes ${local.limits.timers} with the default one, so ${local.limits.timers - 1} here." if count >= local.limits.timers],
      [for i, timer in local.given_timers[name] : "timers[${i}].filters is missing. Say which cases the timer is for." if timer.filters == null],
      [for at, t in local.thresholds[name] : "${at}.breach_threshold_in_minutes is missing. Use whole minutes, ${local.limits.breach_minutes} or more and after the warning." if t.breach == null],
      [for at, t in local.thresholds[name] : "${at}.breach_threshold_in_minutes is ${t.breach}. Use whole minutes, ${local.limits.breach_minutes} or more and after the warning." if t.breach != null && (t.breach < local.limits.breach_minutes || t.breach != floor(t.breach))],
      [
        for at, t in local.thresholds[name] : "${at}.warning_threshold_in_minutes is ${t.warning}. Use whole minutes, ${local.limits.warning_minutes} or more and before the breach, or leave it out."
        if t.warning != null && (t.warning < local.limits.warning_minutes || t.warning != floor(t.warning) || (t.breach != null && t.warning >= t.breach))
      ],
      [for at, items in local.lists[name] : "${at} is an empty list. ${contains(["set_criteria", "pause_criteria"], at) ? "Leave it out, or give it a check" : "Give it a check"}." if length(items) == 0],
      [for at, x in local.items[name] : "${at} has no property. An item is one check, with a property and the values its operator needs, or one group, with any or all." if length(x.groups) == 0 && !startswith(x.property, "customFields.") && trimspace(x.property) == ""],
      [for at, x in local.items[name] : "${at} has ${join(" and ", x.parts)}. An item is one check, with a property and the values its operator needs, or one group, with any or all. Split it up." if length(x.parts) > 1],
      [for at, x in local.items[name] : "${at}.operator does not go with a group. Leave it out, or put it on the checks inside." if length(x.groups) > 0 && !contains(x.parts, "property") && x.operator != null],
      [for at, x in local.items[name] : "${at}.${x.groups[0]} is an empty list. Give it a check." if length(x.groups) > 0 && length(x.children) == 0],
      [
        for at, x in local.items[name] : "${at} is a third level of groups. Graph takes two, counting a list of several items as one. Move its checks up into ${replace(at, "/\\[[0-9]+\\]$/", "")}."
        if length(x.groups) > 0 && (x.level == 3 || (x.level == 2 && !contains(keys(local.lone_groups[name]), x.list)))
      ],
      [
        # The key of a custom field may not be known yet, and would then hide the message.
        for at, c in local.checks[name] : "${at}.operator is \"${c.operator}\", which does not go with ${startswith(c.property, "customFields.") ? "a custom field" : c.property}. Use ${local.operator_choices[try(local.specs[name][at].kind, "other")]}."
        if !contains(local.fitting_operators[name][at], c.operator)
      ],
      [
        for at, c in local.checks[name] : "${at}.property is ${c.property}, which only incident cases have. Use a property that every case has, or case_type incidentCase if the policy is meant for incidents."
        if try(local.specs[name][at].incident_only, false) && policy.case_type != "incidentCase"
      ],
    ))
  }

  # What is wrong with the values themselves, which a caller may work out in the same run.
  value_problems = {
    for name, policy in local.policies : name => sort(concat(
      [for text in [policy.description] : "description has ${length(text)} characters. Graph takes ${local.limits.description_length}." if text != null && length(text) > local.limits.description_length],
      [for at, c in local.checks[name] : "${at}.property is customFields. with no field after it. Write customFields.<key>." if startswith(c.property, "customFields.") && !can(regex("^customFields\\.\\S", c.property))],
      [for at, x in local.items[name] : "${at}.values does not go with a group. Leave it out, or put it on the checks inside." if length(x.groups) > 0 && !contains(x.parts, "property") && length(x.values) > 0],
      [for at, c in local.checks[name] : "${at}.values is given, and ${c.operator} takes none. Leave it out." if contains(local.valueless_operators, c.operator) && length(c.values) > 0],
      [for at, c in local.checks[name] : "${at}.values is missing. ${c.operator} needs at least one." if trimspace(c.property) != "" && contains(local.fitting_operators[name][at], c.operator) && !contains(local.valueless_operators, c.operator) && length(c.values) == 0],
      [
        for at, x in local.items[name] : "${at}.values has a blank value. Fill it in."
        if !contains(local.valueless_operators, coalesce(x.operator, "equals")) && anytrue([for value in x.values : value == null || trimspace(value) == ""])
      ],
      [
        for part in ["set_criteria", "pause_criteria"] : "${part} is the same as exit_criteria, which Graph refuses. Change one of them."
        if try(length(local.lists[name].exit_criteria) > 0 && jsonencode(local.criteria[name][part]) == jsonencode(local.criteria[name].exit_criteria), false)
      ],
    ))
  }

  # What the plan says about those. Terraform hides a message that has anything sensitive in it. These hold names,
  # places in the input, case types, properties, operators, lengths and thresholds, and never a description
  # or a value, so nonsensitive() gives nothing away.
  shared_message = nonsensitive("${length(local.shared_problems)} problem(s) with sla_policies:\n  - ${join("\n  - ", local.shared_problems)}")
  messages       = { for name in local.names : name => nonsensitive("${length(local.problems[name])} problem(s) with sla_policies[\"${name}\"]:\n  - ${join("\n  - ", local.problems[name])}") }
  value_messages = { for name in local.names : name => nonsensitive("${length(local.value_problems[name])} problem(s) with values in sla_policies[\"${name}\"]:\n  - ${join("\n  - ", local.value_problems[name])}") }
}

# ---- what Graph reports --------------------------------------------------------------------------
locals {
  # The case type that each policy is made for. Only its address has it, and an address without one, such
  # as a mocked one, gives null. So does a policy that is not there, as in a refresh-only plan after one was
  # added to the input.
  actual_case_types = {
    for name in local.names : name => try(regex("(?i)/caseTypeConfigurations/([^/]+)/slaPolicies/", msgraph_resource.sla_policy[name].resource_url)[0], null)
  }

  # What the plan says when that is not the one in the input. Terraform builds this when nothing is wrong too. In
  # a refresh-only plan a policy can be in the input and not be made yet, and then it has no address.
  other_case_type_messages = {
    for name in local.names : name => nonsensitive(join(" ", [
      "sla_policies[\"${name}\"].case_type is ${local.address_types[name]}, and the policy that Terraform has for it is for",
      "${coalesce(local.actual_case_types[name], "another case type")}: ${try(msgraph_resource.sla_policy[name].resource_url, "not there yet")}.",
      "Graph cannot move a policy to another case type. To keep that policy, give it the case_type it has. If the next plan would then replace it,",
      "an apply that failed has stored the other case_type: take terraform_data.case_type[\"${name}\"] out of the state first.",
      "To delete it and have one for ${local.address_types[name]}, apply with -replace for msgraph_resource.sla_policy[\"${name}\"].",
    ]))
  }

  # Each of the two resources read the policy after its own last call, so the later answer is current.
  updates = {
    for name, r in msgraph_resource.sla_policy : name => {
      for field in ["updated_at", "updated_by"] : field => (
        try(timecmp(r.output.updated_at, msgraph_update_resource.optional_parts[name].output.updated_at) > 0, false) ?
        r.output[field] : try(msgraph_update_resource.optional_parts[name].output[field], null)
      )
    }
  }
}
