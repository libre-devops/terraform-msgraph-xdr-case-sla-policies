# Tests with a mocked msgraph provider: no cloud, no credentials. They pin the contract: the whole body
# of a policy and of the four parts sent after it, how criteria become blocks, what the plan refuses and
# in what words, what only warns, what the outputs give once Graph has answered, and what is kept secret.

mock_provider "msgraph" {}

variables {
  # Nothing is wrong with this policy. The runs below add to it, or spoil it.
  sound = {
    case_type     = "incidentCase"
    exit_criteria = [{ property = "status", values = ["Closed"] }]
    default_timer = { breach_threshold_in_minutes = 480 }
  }

  high = [{ property = "priority", values = ["High"] }]

  block     = "#microsoft.graph.security.caseManagement.slaPolicyCriteriaBlock"
  condition = "#microsoft.graph.security.caseManagement.slaPolicyCondition"
  closed    = "22222222-2222-2222-2222-222222222222" # the status Closed, in Graph
}

# ---- what is sent --------------------------------------------------------------------------------
run "nothing_by_default" {
  command = plan

  assert {
    condition     = length(msgraph_resource.sla_policy) + length(msgraph_update_resource.optional_parts) + length(terraform_data.case_type) == 0
    error_message = "With no policies, nothing should be created."
  }

  assert {
    condition     = length(output.ids) == 0 && length(output.sla_policies) == 0
    error_message = "With no policies, the outputs should be empty."
  }
}

run "a_policy_with_only_what_it_needs" {
  command = plan

  variables {
    sla_policies = { "Close in eight hours" = var.sound }
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["Close in eight hours"].body) == jsonencode({
      displayName  = "Close in eight hours"
      isActive     = true
      exitCriteria = { logicalOperator = "and", conditions = [{ "@odata.type" = var.condition, property = "status", operator = "equals", values = [var.closed] }] }
      timers       = [{ order = 0, isDefault = true, filters = null, breachThresholdInMinutes = 480, warningThresholdInMinutes = null }]
    })
    error_message = "The policy should go out whole, with isActive, without the parts it does not have, and with nulls for the warning and the filters its default timer does without."
  }

  assert {
    condition     = jsonencode(msgraph_update_resource.optional_parts["Close in eight hours"].body) == jsonencode({ description = null, pauseCriteria = null, recalculateCondition = null, setCriteria = null })
    error_message = "The parts a policy does without should go out as nulls, which clears any it has."
  }

  assert {
    condition     = msgraph_resource.sla_policy["Close in eight hours"].url == "security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies"
    error_message = "The case type belongs in the address."
  }

  assert {
    condition     = terraform_data.case_type["Close in eight hours"].input == "incidentCase"
    error_message = "The case type should be kept, so that a new one replaces the policy."
  }

  assert {
    condition = jsonencode([msgraph_resource.sla_policy["Close in eight hours"].response_export_values, msgraph_update_resource.optional_parts["Close in eight hours"].response_export_values]) == jsonencode([
      { created_at = "createdDateTime", created_by = "createdBy", timer_ids = "timers[].policyTimerId", updated_at = "lastModifiedDateTime", updated_by = "lastModifiedBy" },
      { updated_at = "lastModifiedDateTime", updated_by = "lastModifiedBy" },
    ])
    error_message = "Each output should come from the property of the policy that has it."
  }
}

run "a_policy_with_everything" {
  command = plan

  variables {
    sla_policies = {
      "Everything" = {
        case_type                   = "incidentCase"
        description                 = "Every input set."
        enabled                     = false
        set_criteria                = [{ property = "severity", values = ["High", "Medium"] }, { property = "tags", values = ["VIP"] }]
        exit_criteria               = [{ property = "status", values = ["Closed"] }]
        pause_criteria              = [{ property = "assignedTo", operator = "isEmpty" }]
        reset_time_on_recalculation = false
        timers = [
          { filters = [{ property = "severity", values = ["High"] }], warning_threshold_in_minutes = 30, breach_threshold_in_minutes = 60 },
          { filters = [{ property = "severity", values = ["Medium"] }], breach_threshold_in_minutes = 120 },
        ]
        default_timer = { warning_threshold_in_minutes = 240, breach_threshold_in_minutes = 480 }
      }
    }
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["Everything"].body) == jsonencode({
      displayName = "Everything"
      description = "Every input set."
      isActive    = false
      setCriteria = { logicalOperator = "and", conditions = [
        { "@odata.type" = var.condition, property = "severity", operator = "equals", values = ["High", "Medium"] },
        { "@odata.type" = var.condition, property = "tags", operator = "anyOf", values = ["VIP"] },
      ] }
      exitCriteria         = { logicalOperator = "and", conditions = [{ "@odata.type" = var.condition, property = "status", operator = "equals", values = [var.closed] }] }
      pauseCriteria        = { logicalOperator = "and", conditions = [{ "@odata.type" = var.condition, property = "assignedTo", operator = "isEmpty", values = [] }] }
      recalculateCondition = { shouldResetTime = false }
      timers = [
        {
          order   = 0, isDefault = false, breachThresholdInMinutes = 60, warningThresholdInMinutes = 30
          filters = { logicalOperator = "and", conditions = [{ "@odata.type" = var.condition, property = "severity", operator = "equals", values = ["High"] }] }
        },
        {
          order   = 1, isDefault = false, breachThresholdInMinutes = 120, warningThresholdInMinutes = null
          filters = { logicalOperator = "and", conditions = [{ "@odata.type" = var.condition, property = "severity", operator = "equals", values = ["Medium"] }] }
        },
        { order = 2, isDefault = true, filters = null, breachThresholdInMinutes = 480, warningThresholdInMinutes = 240 },
      ]
    })
    error_message = "The policy should go out whole, with its timers in the order given and the default one last."
  }

  assert {
    condition = jsonencode(msgraph_update_resource.optional_parts["Everything"].body) == jsonencode({
      for part in ["description", "pauseCriteria", "recalculateCondition", "setCriteria"] : part => msgraph_resource.sla_policy["Everything"].body[part]
    })
    error_message = "The four parts should be the ones the policy was made with, and nothing else."
  }
}

# A list whose items all have to match, as the block that Graph wants. The one at the root has no type,
# because Graph gives it back without. One inside another has its type, because Graph gives it back with.
run "how_criteria_become_blocks" {
  command = plan

  variables {
    sla_policies = {
      for name, criteria in {
        "a group alone"             = [{ any = [{ property = "priority", values = ["High"] }, { property = "assignedTo", operator = "isEmpty" }] }]
        "a group beside a check"    = [{ property = "priority", values = ["High"] }, { any = [{ property = "tags", values = ["VIP"] }] }]
        "a group of every item"     = [{ all = [{ property = "priority", values = ["High"] }, { property = "tags", values = ["VIP"] }] }]
        "groups in a group alone"   = [{ any = [{ all = [{ property = "priority", values = ["High"] }, { property = "tags", values = ["VIP"] }] }, { property = "assignedTo", operator = "isEmpty" }] }]
        "two groups beside another" = [{ any = [{ property = "priority", values = ["High"] }] }, { all = [{ property = "tags", values = ["VIP"] }] }]
      } : name => merge(var.sound, { set_criteria = criteria })
    }
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["a group alone"].body.setCriteria) == jsonencode({ logicalOperator = "or", conditions = [
      { "@odata.type" = var.condition, property = "priority", operator = "equals", values = ["High"] },
      { "@odata.type" = var.condition, property = "assignedTo", operator = "isEmpty", values = [] },
    ] })
    error_message = "A group that is all its list holds should be the root itself."
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["a group beside a check"].body.setCriteria) == jsonencode({ logicalOperator = "and", conditions = [
      { "@odata.type" = var.condition, property = "priority", operator = "equals", values = ["High"] },
      { "@odata.type" = var.block, logicalOperator = "or", conditions = [{ "@odata.type" = var.condition, property = "tags", operator = "anyOf", values = ["VIP"] }] },
    ] })
    error_message = "A group beside a check should be a block inside a root that needs both."
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["a group of every item"].body.setCriteria) == jsonencode({ logicalOperator = "and", conditions = [
      { "@odata.type" = var.condition, property = "priority", operator = "equals", values = ["High"] },
      { "@odata.type" = var.condition, property = "tags", operator = "anyOf", values = ["VIP"] },
    ] })
    error_message = "all should be an and."
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["groups in a group alone"].body.setCriteria) == jsonencode({ logicalOperator = "or", conditions = [
      { "@odata.type" = var.block, logicalOperator = "and", conditions = [
        { "@odata.type" = var.condition, property = "priority", operator = "equals", values = ["High"] },
        { "@odata.type" = var.condition, property = "tags", operator = "anyOf", values = ["VIP"] },
      ] },
      { "@odata.type" = var.condition, property = "assignedTo", operator = "isEmpty", values = [] },
    ] })
    error_message = "A group that is all its list holds should have room for a group inside it."
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["two groups beside another"].body.setCriteria) == jsonencode({ logicalOperator = "and", conditions = [
      { "@odata.type" = var.block, logicalOperator = "or", conditions = [{ "@odata.type" = var.condition, property = "priority", operator = "equals", values = ["High"] }] },
      { "@odata.type" = var.block, logicalOperator = "and", conditions = [{ "@odata.type" = var.condition, property = "tags", operator = "anyOf", values = ["VIP"] }] },
    ] })
    error_message = "Two groups should be two blocks inside a root that needs both."
  }
}

# The type is written out again for every list and every level, and a key left out of one of those places fails
# only there. Each policy has one shape of group, in all four lists, with a check on every level.
run "every_list_takes_every_shape_of_group" {
  command = plan

  variables {
    sla_policies = {
      for shape in ["any any", "any all", "all any", "all all"] : shape => merge(var.sound, {
        for list in ["set_criteria", "exit_criteria", "pause_criteria"] : list => [{
          (split(" ", shape)[0]) = [
            { property = "displayName", operator = "notEquals", values = [list] },
            { (split(" ", shape)[1]) = [{ property = "displayName", operator = "notEquals", values = ["inner ${list}"] }] },
          ]
        }]
        }, {
        timers = [{
          filters = [{
            (split(" ", shape)[0]) = [
              { property = "displayName", operator = "notEquals", values = ["filters"] },
              { (split(" ", shape)[1]) = [{ property = "displayName", operator = "notEquals", values = ["inner filters"] }] },
            ]
          }]
          breach_threshold_in_minutes = 60
        }]
      })
    }
  }

  assert {
    condition = alltrue(flatten([
      for shape, r in msgraph_resource.sla_policy : [
        for list, root in { set_criteria = r.body.setCriteria, exit_criteria = r.body.exitCriteria, pause_criteria = r.body.pauseCriteria, filters = r.body.timers[0].filters } : [
          jsonencode([for c in [root.conditions[0], root.conditions[1].conditions[0]] : [c.property, c.operator, c.values]]) == jsonencode([["displayName", "notEquals", [list]], ["displayName", "notEquals", ["inner ${list}"]]])
        ]
      ]
    ]))
    error_message = "Each list should take a check on every level of every group, with its operator and its values."
  }
}

run "the_operator_when_none_is_given" {
  command = plan

  variables {
    sla_policies = {
      "Defaults" = merge(var.sound, {
        set_criteria = [
          for property in [
            "assignedTo", "categories", "classification", "closingNotes", "createdDateTime", "customFields.0f8fad5b", "description", "determination", "displayName",
            "dueDateTime", "lastModifiedDateTime", "priority", "serviceSources", "severity", "status", "systemTags", "tags",
          ] : { property = property, values = ["unknown"] }
        ]
      })
    }
  }

  assert {
    condition     = [for c in msgraph_resource.sla_policy["Defaults"].body.setCriteria.conditions : c.property if c.operator == "anyOf"] == ["categories", "serviceSources", "systemTags", "tags"]
    error_message = "A property that holds a list should be compared with anyOf."
  }

  assert {
    condition     = length([for c in msgraph_resource.sla_policy["Defaults"].body.setCriteria.conditions : c if c.operator == "equals"]) == 13
    error_message = "Every other property, a custom field too, should be compared with equals."
  }

  # The priority here is not a documented one.
  expect_failures = [check.values_are_known]
}

run "the_settings_every_call_shares" {
  command = plan

  variables {
    sla_policies              = { "One" = var.sound }
    api_version               = "v1.0"
    ignore_missing_property   = true
    retry_error_message_regex = ["temporarily unavailable"]
    timeouts                  = { create = "1m", delete = "2m", read = "3m", update = "4m" }
  }

  assert {
    condition = alltrue([
      for r in [msgraph_resource.sla_policy["One"], msgraph_update_resource.optional_parts["One"]] :
      r.api_version == "v1.0" && r.ignore_missing_property == true && r.update_method == "PATCH"
      && r.timeouts.create == "1m" && r.timeouts.delete == "2m" && r.timeouts.read == "3m" && r.timeouts.update == "4m"
    ])
    error_message = "Both resources should take the version, the drift rule and the timeouts."
  }

  assert {
    condition     = msgraph_update_resource.optional_parts["One"].retry.error_message_regex == tolist(["temporarily unavailable"])
    error_message = "retry_error_message_regex should reach the update of the optional parts."
  }

  assert {
    condition     = msgraph_resource.sla_policy["One"].retry == null
    error_message = "retry_error_message_regex should not reach the policy: the provider matches it against an answer that worked too, and would create the policy again."
  }

  assert {
    condition     = can(regex("(?m)^GET https://graph.microsoft.com/v1.0/security/", local.answers_not_to_retry))
    error_message = "An expression should be tested against the address in the version that is used."
  }
}

# The provider refuses an empty list, in an error that does not name the input.
run "no_retry_expressions_means_none" {
  command = plan

  variables {
    sla_policies              = { "One" = var.sound }
    retry_error_message_regex = []
  }

  assert {
    condition     = msgraph_update_resource.optional_parts["One"].retry == null
    error_message = "An empty list should count as one that was not given."
  }
}

# Null for everything that may be left out, which is how a caller's own optional input arrives.
run "null_takes_every_default" {
  command = plan

  variables {
    api_version               = null
    ignore_missing_property   = null
    retry_error_message_regex = null
    timeouts                  = null
    sla_policies = {
      "One" = merge(var.sound, {
        description                 = null
        enabled                     = null
        set_criteria                = null
        pause_criteria              = null
        reset_time_on_recalculation = null
        timers                      = null
      })
    }
  }

  assert {
    condition = alltrue([
      for r in [msgraph_resource.sla_policy["One"], msgraph_update_resource.optional_parts["One"]] :
      r.api_version == "beta" && r.ignore_missing_property == false && r.retry == null && r.timeouts.create == null
    ])
    error_message = "By default both resources should use Graph beta, show what Graph leaves out as a change, and leave retries and timeouts to the provider."
  }

  assert {
    condition     = msgraph_resource.sla_policy["One"].body.isActive == true && length(msgraph_resource.sla_policy["One"].body.timers) == 1 && length(keys(msgraph_resource.sla_policy["One"].body)) == 4
    error_message = "By default a policy should be on, with its default timer alone and none of the optional parts."
  }
}

run "no_policies_at_all" {
  command = plan

  variables {
    sla_policies = null
  }

  assert {
    condition     = length(msgraph_resource.sla_policy) == 0
    error_message = "Null should be the same as no policies."
  }
}

# As far as each limit goes, and no message.
run "everything_up_to_the_limits" {
  command = plan

  variables {
    sla_policies = merge(
      { for n in range(28) : "Filler ${n}" => var.sound },
      {
        (join("", [for n in range(150) : "n"])) = merge(var.sound, {
          description  = join("", [for n in range(1000) : "words"])
          timers       = [for n in range(14) : { filters = [{ property = "displayName", values = ["Rule ${n}"] }], breach_threshold_in_minutes = 60 }]
          set_criteria = [{ any = [{ all = var.high }, { all = [{ property = "tags", values = ["VIP"] }] }] }]
        })
        "The shortest times" = merge(var.sound, {
          default_timer = { warning_threshold_in_minutes = 3, breach_threshold_in_minutes = 5 }
        })
      },
    )
  }

  assert {
    condition     = length(msgraph_resource.sla_policy) == 30 && length(local.shared_problems) + sum([for name in local.names : length(local.problems[name]) + length(local.value_problems[name])]) == 0
    error_message = "30 policies, 150 characters, 5,000 characters, 15 timers, two levels and the shortest times should all pass."
  }
}

# ---- what Graph reports --------------------------------------------------------------------------
run "what_the_outputs_give" {
  variables {
    sla_policies = {
      "Reported" = merge(var.sound, {
        description    = "Set here."
        set_criteria   = var.high
        pause_criteria = [{ property = "tags", values = ["Waiting"] }]
        timers         = [{ filters = var.high, warning_threshold_in_minutes = 30, breach_threshold_in_minutes = 60 }]
      })
    }
  }

  override_resource {
    target = msgraph_resource.sla_policy
    values = {
      id           = "8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
      resource_url = "security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies/8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
      output = {
        created_at = "2026-11-30T09:00:00Z"
        created_by = "11111111-1111-1111-1111-111111111111"
        timer_ids  = ["first", "default"]
        updated_at = "2026-12-01T09:00:00Z"
        updated_by = "33333333-3333-3333-3333-333333333333"
      }
    }
  }

  override_resource {
    target = msgraph_update_resource.optional_parts
    values = {
      output = {
        updated_at = "2026-12-01T09:00:01Z"
        updated_by = "22222222-2222-2222-2222-222222222222"
      }
    }
  }

  assert {
    condition     = output.ids == { "Reported" = "8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c" }
    error_message = "ids should map each name to the id Graph gave."
  }

  assert {
    condition = jsonencode(output.sla_policies) == jsonencode({
      "Reported" = {
        id         = "8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
        case_type  = "incidentCase"
        url        = "security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies/8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
        enabled    = true
        timer_ids  = ["first", "default"]
        created_at = "2026-11-30T09:00:00Z"
        created_by = "11111111-1111-1111-1111-111111111111"
        updated_at = "2026-12-01T09:00:01Z"
        updated_by = "22222222-2222-2222-2222-222222222222"
      }
    })
    error_message = "sla_policies should give what Graph reports, with the later of the two changes."
  }

  assert {
    condition     = msgraph_update_resource.optional_parts["Reported"].url == msgraph_resource.sla_policy["Reported"].resource_url
    error_message = "The four parts should go to the policy's own address."
  }
}

# Under another name, because a mocked policy that is there already keeps what it reported.
run "when_the_policy_itself_changed_last" {
  variables {
    sla_policies = { "Changed last" = var.sound }
  }

  override_resource {
    target = msgraph_resource.sla_policy
    values = {
      output = { created_at = null, created_by = null, timer_ids = ["default"], updated_at = "2026-12-01T09:00:02Z", updated_by = "11111111-1111-1111-1111-111111111111" }
    }
  }

  override_resource {
    target = msgraph_update_resource.optional_parts
    values = {
      output = { updated_at = "2026-12-01T09:00:01Z", updated_by = "22222222-2222-2222-2222-222222222222" }
    }
  }

  assert {
    condition     = output.sla_policies["Changed last"].updated_at == "2026-12-01T09:00:02Z" && output.sla_policies["Changed last"].updated_by == "11111111-1111-1111-1111-111111111111"
    error_message = "The outputs should give the later of the two changes."
  }
}

# ---- a policy that was there before --------------------------------------------------------------
# The address is all that says which case type an imported policy is for. It is known at plan here, as it
# is after an import.
run "refuses_an_imported_policy_of_another_case_type" {
  command = plan

  variables {
    sla_policies = { "Imported" = merge(var.sound, { case_type = "genericCase" }) }
  }

  override_resource {
    target          = msgraph_resource.sla_policy
    override_during = plan
    values = {
      resource_url = "/security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies/8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
    }
  }

  expect_failures = [msgraph_update_resource.optional_parts]

  assert {
    condition = local.other_case_type_messages["Imported"] == join(" ", [
      "sla_policies[\"Imported\"].case_type is genericCase, and the policy that Terraform has for it is for incidentCase:",
      "/security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies/8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c.",
      "Graph cannot move a policy to another case type. To keep that policy, give it the case_type it has. If the next plan would then replace it,",
      "an apply that failed has stored the other case_type: take terraform_data.case_type[\"Imported\"] out of the state first.",
      "To delete it and have one for genericCase, apply with -replace for msgraph_resource.sla_policy[\"Imported\"].",
    ])
    error_message = "The message should have the two case types, and both ways on."
  }
}

# As someone may write an address by hand: without the slash in front, and in other capitals.
run "takes_an_imported_policy_of_the_same_case_type" {
  command = plan

  variables {
    sla_policies = { "Imported" = merge(var.sound, { case_type = "genericCase" }) }
  }

  override_resource {
    target          = msgraph_resource.sla_policy
    override_during = plan
    values = {
      resource_url = "security/casemanagement/casetypeconfigurations/genericcase/slapolicies/8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
    }
  }

  assert {
    condition     = local.actual_case_types["Imported"] == "genericcase"
    error_message = "The case type should be found in the address, whatever its capitals."
  }
}

# ---- sensitive values ----------------------------------------------------------------------------
# Names and rules are no secret, descriptions and values may be. One that is must not take the rest of
# its policy, or another policy, off the screen.
run "a_sensitive_value_hides_only_itself" {
  command = plan

  variables {
    sla_policies = {
      # Each list has one value that is sensitive, and a group with a list of values that is.
      "Secret" = merge(var.sound, {
        description    = sensitive("For the board.")
        set_criteria   = [{ property = "tags", values = ["VIP", sensitive("Set")] }, { any = [{ property = "assignedTo", values = sensitive(["duty@example.com"]) }] }]
        exit_criteria  = [{ property = "tags", values = ["VIP", sensitive("Exit")] }, { any = [{ property = "assignedTo", values = sensitive(["duty@example.com"]) }] }]
        pause_criteria = [{ property = "tags", values = ["VIP", sensitive("Pause")] }, { any = [{ property = "assignedTo", values = sensitive(["duty@example.com"]) }] }]
        timers         = [{ filters = [{ property = "tags", values = ["VIP", sensitive("Filter")] }, { any = [{ property = "assignedTo", values = sensitive(["duty@example.com"]) }] }], breach_threshold_in_minutes = 60 }]
      })
      "Plain" = merge(var.sound, { description = "For everyone." })
    }
  }

  assert {
    condition = alltrue(flatten([
      for body in [msgraph_resource.sla_policy["Secret"].body] : [
        for list in [body.setCriteria, body.exitCriteria, body.pauseCriteria, body.timers[0].filters] : [
          !issensitive(list.conditions[0].property), !issensitive(list.conditions[0].values), !issensitive(list.conditions[0].values[0]),
          !issensitive(list.conditions[1].conditions), !issensitive(list.conditions[1].conditions[0].property),
        ]
      ]
    ]))
    error_message = "Everything in criteria and filters but the sensitive values themselves should stay readable in the plan."
  }

  assert {
    condition = alltrue(flatten([
      issensitive(msgraph_resource.sla_policy["Secret"].body.description),
      issensitive(msgraph_update_resource.optional_parts["Secret"].body.description),
      [
        for body in [msgraph_resource.sla_policy["Secret"].body] : [
          for list in [body.setCriteria, body.exitCriteria, body.pauseCriteria, body.timers[0].filters] : [issensitive(list.conditions[0].values[1]), issensitive(list.conditions[1].conditions[0].values)]
        ]
      ],
    ]))
    error_message = "A sensitive value should stay one, wherever it is sent."
  }

  assert {
    condition = alltrue([
      !issensitive(msgraph_resource.sla_policy["Secret"].body.displayName), !issensitive(msgraph_resource.sla_policy["Secret"].body.isActive),
      !issensitive(msgraph_resource.sla_policy["Plain"].body.description), !issensitive(msgraph_update_resource.optional_parts["Secret"].body.pauseCriteria), !issensitive(output.sla_policies),
    ])
    error_message = "The rest of the policy, the other policy and the outputs should not be hidden with it."
  }
}

# The resources are keyed by the names, and Terraform takes no secret as a key.
run "a_map_that_is_sensitive_as_a_whole_plans" {
  command = plan

  module {
    source = "./tests/sensitive-map"
  }

  assert {
    condition     = output.names == ["Escalation"]
    error_message = "A map that is sensitive as a whole should still be planned."
  }
}

# ---- a value nobody knows at plan ----------------------------------------------------------------
run "values_from_the_same_run_plan" {
  command = plan

  module {
    source = "./tests/unknown-values"
  }

  variables {
    analyst  = "duty@example.com"
    field_id = "0f8fad5b-d9cb-469f-a165-70867728950e"
  }

  assert {
    condition     = keys(output.sla_policies) == ["Escalation"]
    error_message = "A policy whose description, value and custom field are not known yet should still be planned."
  }

  assert {
    condition     = output.sla_policies["Escalation"].case_type == "genericCase" && output.sla_policies["Escalation"].enabled
    error_message = "What the output takes from the input should be known at plan, whatever else in the policy is not."
  }
}

run "values_from_the_same_run_apply" {
  module {
    source = "./tests/unknown-values"
  }

  variables {
    analyst  = "duty@example.com"
    field_id = "0f8fad5b-d9cb-469f-a165-70867728950e"
  }

  override_resource {
    target = module.xdr_case_sla_policies.msgraph_resource.sla_policy
    values = {
      id = "8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
    }
  }

  assert {
    condition     = output.policy_id_in_the_rule == "8f3b6c2e-2f2a-4b8e-9a1e-2f1c4d5a6b7c"
    error_message = "Another resource should be able to use the policy's id in the same run."
  }
}

# The whole of the three messages, with what is wrong between policies, in a policy and with its values. Nothing
# sensitive may keep Terraform from showing one.
run "what_a_refusal_says" {
  command = plan

  variables {
    sla_policies = {
      "Triage" = var.sound
      "TRIAGE" = merge(var.sound, { case_type = "incident", description = sensitive("For the board."), set_criteria = [{ property = "tags", values = [" "] }, { property = "assignedTo", values = [sensitive("")] }] })
    }
  }

  expect_failures = [terraform_data.guard, terraform_data.case_type]

  assert {
    condition = jsonencode([local.shared_message, local.messages["TRIAGE"], local.value_messages["TRIAGE"]]) == jsonencode([
      "1 problem(s) with sla_policies:\n  - These names differ only in capitals, and Graph takes them for one: \"TRIAGE\", \"Triage\". Keep one and rename the rest. Renaming a policy that Graph has deletes it and creates another.",
      "1 problem(s) with sla_policies[\"TRIAGE\"]:\n  - case_type is \"incident\". Use incidentCase, genericCase or exposureCase.",
      "2 problem(s) with values in sla_policies[\"TRIAGE\"]:\n  - set_criteria[0].values has a blank value. Fill it in.\n  - set_criteria[1].values has a blank value. Fill it in.",
    ])
    error_message = "Each message should say how much is wrong, where, and what to do."
  }

  assert {
    condition     = !issensitive(local.shared_message) && !issensitive(local.messages["TRIAGE"]) && !issensitive(local.value_messages["TRIAGE"])
    error_message = "Terraform should be able to show all three."
  }
}

run "refuses_names_graph_would_not_take" {
  command = plan

  variables {
    sla_policies = {
      "  "                                    = var.sound
      "Triage"                                = var.sound
      "TRIAGE"                                = var.sound
      (join("", [for n in range(151) : "n"])) = var.sound
    }
  }

  expect_failures = [terraform_data.guard, terraform_data.case_type]

  assert {
    condition     = local.shared_problems == tolist(["These names differ only in capitals, and Graph takes them for one: \"TRIAGE\", \"Triage\". Keep one and rename the rest. Renaming a policy that Graph has deletes it and creates another."])
    error_message = "Names that are the same but for their capitals should be refused."
  }

  assert {
    condition = { for name, problems in local.problems : name => problems if length(problems) > 0 } == {
      "  "                                    = tolist(["The name is blank. The key is the policy's name in the portal."])
      (join("", [for n in range(151) : "n"])) = tolist(["The name has 151 characters. Graph takes 150."])
    }
    error_message = "A name that is blank or too long should be refused."
  }
}

run "refuses_more_policies_than_a_tenant_takes" {
  command = plan

  variables {
    sla_policies = { for n in range(31) : "Policy ${n}" => var.sound }
  }

  expect_failures = [terraform_data.guard]

  assert {
    condition     = local.shared_problems == tolist(["There are 31 policies. A tenant takes 30 across its case types."])
    error_message = "More than 30 policies should be refused."
  }
}

# As left out, and as left empty in YAML, which is null. Every part of every policy is named in the one plan.
run "refuses_what_is_missing" {
  command = plan

  variables {
    sla_policies = {
      "Empty"    = null
      "Left out" = { timers = [{}] }
      "Null"     = { case_type = null, exit_criteria = null, timers = [null, { filters = null, breach_threshold_in_minutes = null, warning_threshold_in_minutes = 30 }], default_timer = { breach_threshold_in_minutes = null } }
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.problems == {
      "Empty" = tolist([
        "case_type is missing. Use incidentCase, genericCase or exposureCase.",
        "default_timer is missing. Give it a breach_threshold_in_minutes. It times the cases no other timer is for.",
        "exit_criteria is missing. Say when the policy ends for a case, such as when its status is Closed.",
      ])
      "Left out" = tolist([
        "case_type is missing. Use incidentCase, genericCase or exposureCase.",
        "default_timer is missing. Give it a breach_threshold_in_minutes. It times the cases no other timer is for.",
        "exit_criteria is missing. Say when the policy ends for a case, such as when its status is Closed.",
        "timers[0].breach_threshold_in_minutes is missing. Use whole minutes, 5 or more and after the warning.",
        "timers[0].filters is missing. Say which cases the timer is for.",
      ])
      "Null" = tolist([
        "case_type is missing. Use incidentCase, genericCase or exposureCase.",
        "default_timer.breach_threshold_in_minutes is missing. Use whole minutes, 5 or more and after the warning.",
        "exit_criteria is missing. Say when the policy ends for a case, such as when its status is Closed.",
        "timers[0].breach_threshold_in_minutes is missing. Use whole minutes, 5 or more and after the warning.",
        "timers[0].filters is missing. Say which cases the timer is for.",
        "timers[1].breach_threshold_in_minutes is missing. Use whole minutes, 5 or more and after the warning.",
        "timers[1].filters is missing. Say which cases the timer is for.",
      ])
    }
    error_message = "Everything a policy needs and lacks should be named, however it is missing."
  }
}

run "refuses_a_case_type_graph_does_not_have" {
  command = plan

  variables {
    sla_policies = { "Broken" = merge(var.sound, { case_type = "incident" }) }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition     = local.problems["Broken"] == tolist(["case_type is \"incident\". Use incidentCase, genericCase or exposureCase."])
    error_message = "A case type Graph does not have should be refused."
  }
}

run "refuses_times_graph_would_not_take" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, {
        timers = [
          { filters = var.high, warning_threshold_in_minutes = 30.5, breach_threshold_in_minutes = 60.5 },
          { filters = [{ property = "priority", values = ["Low"] }], warning_threshold_in_minutes = 60, breach_threshold_in_minutes = 60 },
        ]
        default_timer = { warning_threshold_in_minutes = 2, breach_threshold_in_minutes = 4 }
      })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.problems["Broken"] == tolist([
      "default_timer.breach_threshold_in_minutes is 4. Use whole minutes, 5 or more and after the warning.",
      "default_timer.warning_threshold_in_minutes is 2. Use whole minutes, 3 or more and before the breach, or leave it out.",
      "timers[0].breach_threshold_in_minutes is 60.5. Use whole minutes, 5 or more and after the warning.",
      "timers[0].warning_threshold_in_minutes is 30.5. Use whole minutes, 3 or more and before the breach, or leave it out.",
      "timers[1].warning_threshold_in_minutes is 60. Use whole minutes, 3 or more and before the breach, or leave it out.",
    ])
    error_message = "A time that is too short, not a whole number, or a warning no earlier than its breach should be refused."
  }
}

run "refuses_a_sixteenth_timer" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, { timers = [for n in range(15) : { filters = [{ property = "displayName", values = ["Rule ${n}"] }], breach_threshold_in_minutes = 60 }] })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition     = local.problems["Broken"] == tolist(["timers has 15 timers. A policy takes 15 with the default one, so 14 here."])
    error_message = "More than 15 timers, the default one among them, should be refused."
  }
}

run "refuses_empty_lists" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, {
        set_criteria   = []
        exit_criteria  = []
        pause_criteria = [{ all = [] }]
        timers = [
          { filters = [], breach_threshold_in_minutes = 60 },
          { filters = [{ any = [] }], breach_threshold_in_minutes = 60 },
          { filters = [{ any = [{ property = "priority", values = ["High"] }, { all = [] }, { any = [] }] }], breach_threshold_in_minutes = 60 },
        ]
      })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.problems["Broken"] == tolist([
      "exit_criteria is an empty list. Give it a check.",
      "pause_criteria[0].all is an empty list. Give it a check.",
      "set_criteria is an empty list. Leave it out, or give it a check.",
      "timers[0].filters is an empty list. Give it a check.",
      "timers[1].filters[0].any is an empty list. Give it a check.",
      "timers[2].filters[0].any[1].all is an empty list. Give it a check.",
      "timers[2].filters[0].any[2].any is an empty list. Give it a check.",
    ])
    error_message = "Criteria, filters and groups with nothing in them should be refused, a group in a group too."
  }
}

run "refuses_an_item_that_is_not_one_check_or_one_group" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, {
        set_criteria = [
          null,
          { values = ["High"] },
          { property = " ", values = ["High"] },
          { property = "priority", any = var.high },
          { any = var.high, all = var.high },
          { operator = "equals", all = var.high },
          { any = [null, { property = "priority", operator = "equals", any = [null], all = [] }] },
        ]
      })
      # Split up, the group is no longer the only item of its list, so the one inside it is too deep as well.
      "Alone" = merge(var.sound, { set_criteria = [{ property = "priority", values = ["High"], any = [{ all = var.high }] }] })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.problems == {
      "Alone" = tolist([
        "set_criteria[0] has property and any. An item is one check, with a property and the values its operator needs, or one group, with any or all. Split it up.",
        "set_criteria[0].any[0] is a third level of groups. Graph takes two, counting a list of several items as one. Move its checks up into set_criteria[0].any.",
      ])
      "Broken" = tolist([
        "set_criteria[0] has no property. An item is one check, with a property and the values its operator needs, or one group, with any or all.",
        "set_criteria[1] has no property. An item is one check, with a property and the values its operator needs, or one group, with any or all.",
        "set_criteria[2] has no property. An item is one check, with a property and the values its operator needs, or one group, with any or all.",
        "set_criteria[3] has property and any. An item is one check, with a property and the values its operator needs, or one group, with any or all. Split it up.",
        "set_criteria[4] has any and all. An item is one check, with a property and the values its operator needs, or one group, with any or all. Split it up.",
        "set_criteria[5].operator does not go with a group. Leave it out, or put it on the checks inside.",
        "set_criteria[6].any[0] has no property. An item is one check, with a property and the values its operator needs, or one group, with any or all.",
        "set_criteria[6].any[1] has property and any and all. An item is one check, with a property and the values its operator needs, or one group, with any or all. Split it up.",
        "set_criteria[6].any[1] is a third level of groups. Graph takes two, counting a list of several items as one. Move its checks up into set_criteria[6].any.",
        "set_criteria[6].any[1].any[0] has no property. An item is one check, with a property and the values its operator needs, or one group, with any or all.",
      ])
    }
    error_message = "An item that is neither a check nor a group, or more than one of them, should be refused at every level."
  }

  assert {
    condition     = length(local.value_problems["Broken"]) + length(local.value_problems["Alone"]) == 0
    error_message = "Without a property nobody can say whether values are missing, and values beside a property and a group go with the property."
  }
}

run "refuses_a_third_level_of_groups" {
  command = plan

  variables {
    sla_policies = {
      "Beside a check" = merge(var.sound, { set_criteria = [{ property = "status", values = ["New"] }, { any = [{ all = var.high }] }] })
      "Alone"          = merge(var.sound, { set_criteria = [{ any = [{ all = [{ any = var.high }] }] }] })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.problems == {
      "Alone"          = tolist(["set_criteria[0].any[0].all[0] is a third level of groups. Graph takes two, counting a list of several items as one. Move its checks up into set_criteria[0].any[0].all."])
      "Beside a check" = tolist(["set_criteria[1].any[0] is a third level of groups. Graph takes two, counting a list of several items as one. Move its checks up into set_criteria[1].any."])
    }
    error_message = "Groups deeper than Graph takes should be refused, saying which one to flatten."
  }
}

# One property of each kind, with an operator that goes with another kind.
run "refuses_an_operator_the_property_does_not_take" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, {
        set_criteria = [
          { property = "priority", operator = "contains", values = ["High"] },
          { property = "tags", operator = "equals", values = ["VIP"] },
          { property = "displayName", operator = "anyOf", values = ["Rule"] },
          { property = "createdDateTime", operator = "isEmpty" },
          { property = "dueDateTime", operator = "notEquals", values = ["2026-12-31T00:00:00Z"] },
          { property = "assignedTo", operator = "contains" },
          { property = "customFields.0f8fad5b", operator = "is", values = ["x"] },
          { property = "priority", operator = "changedTo", values = ["High"] },
        ]
      })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.problems["Broken"] == tolist([
      "set_criteria[0].operator is \"contains\", which does not go with priority. Use equals or notEquals with values, or changed without.",
      "set_criteria[1].operator is \"equals\", which does not go with tags. Use anyOf, noneOf, contains or doesNotContain with values, or isEmpty, isNotEmpty or changed without.",
      "set_criteria[2].operator is \"anyOf\", which does not go with displayName. Use equals, notEquals, contains or doesNotContain with values, or isEmpty, isNotEmpty or changed without.",
      "set_criteria[3].operator is \"isEmpty\", which does not go with createdDateTime. Use equals, isBefore or isAfter with values, or changed without.",
      "set_criteria[4].operator is \"notEquals\", which does not go with dueDateTime. Use equals, isBefore or isAfter with values, or isEmpty, isNotEmpty or changed without.",
      "set_criteria[5].operator is \"contains\", which does not go with assignedTo. Use equals or notEquals with values, or isEmpty, isNotEmpty or changed without.",
      "set_criteria[6].operator is \"is\", which does not go with a custom field. Use equals, notEquals, anyOf, noneOf, contains, doesNotContain, isBefore, isAfter, changedTo, changedFrom, greaterThan or lessThan with values, or changed, isEmpty or isNotEmpty without.",
      "set_criteria[7].operator is \"changedTo\", which does not go with priority. Use equals or notEquals with values, or changed without.",
    ])
    error_message = "An operator the property does not take should be refused, saying which ones it takes, and with or without values."
  }

  assert {
    condition     = length(local.value_problems["Broken"]) == 0
    error_message = "Whether values are missing depends on the operator, which has to be put right first."
  }
}

# Also when the case type is missing or misspelt: the plan after this one would refuse the property otherwise.
run "refuses_a_property_the_case_type_does_not_have" {
  command = plan

  variables {
    sla_policies = {
      for case_type in ["genericCase", "exposureCase", "incident"] : case_type => merge(var.sound, {
        case_type      = case_type
        set_criteria   = [{ any = [{ property = "severity", values = ["High"] }, { property = "categories", values = ["Malware"] }] }]
        pause_criteria = [{ property = "systemTags", values = ["Critical"] }, { property = "serviceSources", values = ["microsoftDefenderForEndpoint"] }]
        timers         = [{ filters = [{ property = "classification", values = ["truePositive"] }, { property = "determination", values = ["malware"] }], breach_threshold_in_minutes = 60 }]
      })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = { for name, problems in local.problems : name => [for problem in problems : problem if !startswith(problem, "case_type ")] } == {
      for case_type in ["exposureCase", "genericCase", "incident"] : case_type => [
        for at, property in {
          "pause_criteria[0]"      = "systemTags"
          "pause_criteria[1]"      = "serviceSources"
          "set_criteria[0].any[0]" = "severity"
          "set_criteria[0].any[1]" = "categories"
          "timers[0].filters[0]"   = "classification"
          "timers[0].filters[1]"   = "determination"
        } : "${at}.property is ${property}, which only incident cases have. Use a property that every case has, or case_type incidentCase if the policy is meant for incidents."
      ]
    }
    error_message = "A property that only incident cases have should be refused elsewhere, in criteria and in filters."
  }
}

run "refuses_values_that_do_not_go_with_the_operator" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, {
        set_criteria = [
          { property = "priority" },
          { property = "assignedTo", operator = "isEmpty", values = ["duty@example.com"] },
          { property = "tags", values = ["VIP", " "] },
          { property = "status", values = [null] },
          { any = var.high, values = ["High"] },
          { any = [{ property = "tags", values = [""] }, { property = "priority", values = [] }] },
          { property = "assignedTo", operator = "isEmpty", values = [""] },
        ]
      })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.value_problems["Broken"] == tolist([
      "set_criteria[0].values is missing. equals needs at least one.",
      "set_criteria[1].values is given, and isEmpty takes none. Leave it out.",
      "set_criteria[2].values has a blank value. Fill it in.",
      "set_criteria[3].values has a blank value. Fill it in.",
      "set_criteria[4].values does not go with a group. Leave it out, or put it on the checks inside.",
      "set_criteria[5].any[0].values has a blank value. Fill it in.",
      "set_criteria[5].any[1].values is missing. equals needs at least one.",
      "set_criteria[6].values is given, and isEmpty takes none. Leave it out.",
    ])
    error_message = "Values that are missing, blank, or given where the operator or a group takes none should be refused, in a group too."
  }

  assert {
    condition     = length(local.problems["Broken"]) == 0
    error_message = "What is wrong with a value should be apart from the rest, which never waits for one."
  }
}

# Apart from the rest as well, because the key may be an id made in the same run.
run "refuses_a_custom_field_without_a_key" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, { set_criteria = [{ property = "customFields.", values = ["x"] }, { any = [{ property = "customFields. ", values = ["x"] }, { property = "customFields.0f8fad5b", values = ["x"] }] }] })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.value_problems["Broken"] == tolist([
      "set_criteria[0].property is customFields. with no field after it. Write customFields.<key>.",
      "set_criteria[1].any[0].property is customFields. with no field after it. Write customFields.<key>.",
    ])
    error_message = "A custom field that names no field should be refused."
  }
}

run "refuses_exit_criteria_that_are_the_same_as_the_others" {
  command = plan

  variables {
    sla_policies = {
      "Broken" = merge(var.sound, {
        set_criteria   = [{ all = [{ property = "status", operator = "equals", values = ["Closed"] }] }]
        pause_criteria = [{ property = "status", values = [var.closed] }]
      })
    }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = local.value_problems["Broken"] == tolist([
      "pause_criteria is the same as exit_criteria, which Graph refuses. Change one of them.",
      "set_criteria is the same as exit_criteria, which Graph refuses. Change one of them.",
    ])
    error_message = "Criteria that reach Graph the same as the exit criteria should be refused, however they are written."
  }
}

run "refuses_a_description_that_is_too_long" {
  command = plan

  variables {
    sla_policies = { "Broken" = merge(var.sound, { description = join("", concat(["!"], [for n in range(1000) : "words"])) }) }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition     = local.value_problems["Broken"] == tolist(["description has 5001 characters. Graph takes 5000."])
    error_message = "A description over 5,000 characters should be refused."
  }
}

run "refuses_an_api_version_graph_does_not_have" {
  command = plan

  variables {
    api_version = "v2.0"
  }

  expect_failures = [var.api_version]
}

# The provider tests an expression against an answer that worked as well: the method and address it starts
# with, its status, the code it finds missing, and the body.
run "refuses_a_retry_expression_that_matches_the_start_of_a_read" {
  command = plan

  variables {
    retry_error_message_regex = ["^GET"]
  }

  expect_failures = [var.retry_error_message_regex]
}

# Not the first answer in the text, so ^ has to match at the start of every line.
run "refuses_a_retry_expression_that_matches_the_start_of_a_change" {
  command = plan

  variables {
    retry_error_message_regex = ["^PATCH"]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_expression_that_matches_the_status_of_an_answer_that_worked" {
  command = plan

  variables {
    retry_error_message_regex = ["temporarily unavailable", "OK"]
  }

  expect_failures = [var.retry_error_message_regex]
}

# An error often names a property, and every answer that worked has it in its body.
run "refuses_a_retry_expression_that_matches_the_name_of_a_property" {
  command = plan

  variables {
    retry_error_message_regex = ["exitCriteria"]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "what_an_expression_is_tested_against" {
  command = plan

  variables {
    sla_policies = {
      "Everything" = merge(var.sound, { description = "Words.", set_criteria = var.high, pause_criteria = [{ any = [{ property = "tags", values = ["Waiting"] }] }], reset_time_on_recalculation = true })
    }
  }

  assert {
    condition = alltrue([
      for expression in [
        "^GET https", "^PATCH https", "/beta/", "incidentCase/slaPolicies/", "genericCase/slaPolicies/", "exposureCase/slaPolicies/",
        "^RESPONSE 200: 200 OK$", "^RESPONSE 204: 204 No Content$", "^ERROR CODE UNAVAILABLE$", "(?i)unavailable", "^Response contained no body$",
        "^RESPONSE 404: 404 Not Found$", "^ERROR CODE: notFound$", "\"code\": \"notFound\"", "\"message\": \"Not found\"", "innerError", "request-id",
      ] : can(regex("(?m)${expression}", local.answers_not_to_retry))
    ])
    error_message = "Each of these is in an answer that worked, or in the 404 for a policy that is gone."
  }

  # From what is sent and what is read back, so that a new property cannot be forgotten.
  assert {
    condition = length(setsubtract(
      concat(
        flatten(regexall("\"([^\"]+)\":", jsonencode(msgraph_resource.sla_policy["Everything"].body))),
        flatten([for expression in values(msgraph_resource.sla_policy["Everything"].response_export_values) : regexall("\\w+$", expression)]),
        ["id", "@odata.context", "@odata.etag"],
      ),
      split(" ", split("\n", local.answers_not_to_retry)[length(split("\n", local.answers_not_to_retry)) - 1])
    )) == 0
    error_message = "The last line should have the name of every property in Graph's answers."
  }
}

# A 404 is how Graph says that a policy is gone.
run "refuses_a_retry_on_a_404" {
  command = plan

  variables {
    retry_error_message_regex = ["(?i)not found"]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_expression_that_is_null" {
  command = plan

  variables {
    retry_error_message_regex = [null]
  }

  expect_failures = [var.retry_error_message_regex]
}

run "refuses_a_retry_expression_that_is_not_one" {
  command = plan

  variables {
    retry_error_message_regex = ["temporarily (unavailable"]
  }

  expect_failures = [var.retry_error_message_regex]
}

# ---- what only warns -----------------------------------------------------------------------------
run "warns_about_a_property_it_does_not_know" {
  command = plan

  variables {
    sla_policies = {
      "Newer" = merge(var.sound, { set_criteria = [{ property = "riskScore", operator = "greaterThan", values = ["70"] }, { property = "customFields.0f8fad5b", values = ["x"] }] })
    }
  }

  expect_failures = [check.properties_are_known]

  assert {
    condition     = local.property_warning == "Graph is not known to take these properties, so check the spelling. A custom field is written customFields.<key>. sla_policies[\"Newer\"].set_criteria[0]: riskScore."
    error_message = "A property that is not in the table should be named, and a custom field should not."
  }

  assert {
    condition     = msgraph_resource.sla_policy["Newer"].body.setCriteria.conditions[0].property == "riskScore" && msgraph_resource.sla_policy["Newer"].body.setCriteria.conditions[0].operator == "greaterThan"
    error_message = "It should still go to Graph, which may take it by now."
  }
}

# Graph takes the name of a status too, and Defender then never matches it.
run "a_status_goes_by_its_id" {
  command = plan

  variables {
    sla_policies = {
      "Statuses" = merge(var.sound, {
        set_criteria = [
          { property = "status", operator = "notEquals", values = ["new", "Open", "CLOSED", "ABCDEF01-2345-6789-abcd-ef0123456789"] },
          { property = "displayName", values = ["Closed"] },
        ]
        timers = [{ filters = [{ any = [{ property = "status", values = ["Open"] }] }], breach_threshold_in_minutes = 60 }]
      })
    }
  }

  assert {
    condition = jsonencode([for c in msgraph_resource.sla_policy["Statuses"].body.setCriteria.conditions : c.values]) == jsonencode([
      ["00000000-0000-0000-0000-000000000000", "11111111-1111-1111-1111-111111111111", var.closed, "ABCDEF01-2345-6789-abcd-ef0123456789"],
      ["Closed"],
    ])
    error_message = "The names of the three statuses should go out as their ids, in any capitals. An id should go out as it is, and so should the same word in another property."
  }

  assert {
    condition     = jsonencode(msgraph_resource.sla_policy["Statuses"].body.timers[0].filters.conditions[0].values) == jsonencode(["11111111-1111-1111-1111-111111111111"])
    error_message = "A timer's filters should have the id too."
  }
}

run "warns_about_a_value_graph_does_not_have" {
  command = plan

  variables {
    sla_policies = {
      "Misspelt" = merge(var.sound, { set_criteria = [
        { property = "severity", values = ["Hihg", "MEDIUM"] },
        { property = "priority", values = ["VeryLow", "Urgent", "ABCDEF01-2345-6789-abcd-ef0123456789"] },
        { property = "classification", values = ["truePositve"] },
        { property = "determination", values = ["phising"] },
        { property = "status", values = ["On hold"] },
        { property = "severity", operator = "changed" },
      ] })
    }
  }

  expect_failures = [check.values_are_known]

  assert {
    condition = local.value_warning == join("", [
      "Defender is not known to match these values, so check the spelling. A status is New, Open or Closed, or the id of one that the tenant has added. ",
      "sla_policies[\"Misspelt\"].set_criteria[0]: Hihg; sla_policies[\"Misspelt\"].set_criteria[1]: Urgent, ABCDEF01-2345-6789-abcd-ef0123456789; ",
      "sla_policies[\"Misspelt\"].set_criteria[2]: truePositve; sla_policies[\"Misspelt\"].set_criteria[3]: phising; sla_policies[\"Misspelt\"].set_criteria[4]: On hold.",
    ])
    error_message = "A value that Defender does not know should be named, whatever its capitals, and so should the name of a status that the tenant has added."
  }
}

# Terraform hides a message that has something sensitive in it, and warns about that on every plan, with nothing
# wrong at all. So then a warning names the places alone.
run "a_warning_does_not_quote_what_is_sensitive" {
  command = plan

  variables {
    sla_policies = {
      "Secret"   = merge(var.sound, { set_criteria = [{ property = sensitive("riskScore"), values = ["70"] }, { property = "severity", values = [sensitive("High")] }, { property = "priority", values = [sensitive("Urgent")] }] })
      "Misspelt" = merge(var.sound, { set_criteria = [{ property = "severity", values = ["Hihg"] }] })
    }
  }

  expect_failures = [check.properties_are_known, check.values_are_known]

  assert {
    condition     = !issensitive(local.property_warning) && !issensitive(local.value_warning)
    error_message = "Terraform should be able to show both messages."
  }

  assert {
    condition     = nonsensitive(local.property_warning) == "Graph is not known to take these properties, so check the spelling. A custom field is written customFields.<key>. sla_policies[\"Secret\"].set_criteria[0]."
    error_message = "The property should be named by its place."
  }

  assert {
    condition     = nonsensitive(local.value_warning) == "Defender is not known to match these values, so check the spelling. A status is New, Open or Closed, or the id of one that the tenant has added. sla_policies[\"Misspelt\"].set_criteria[0]; sla_policies[\"Secret\"].set_criteria[2]."
    error_message = "Each value that is wrong should be named by its place, in the other policy too, and one that is right should not."
  }
}

# Every documented value, so that none of them warns.
run "does_not_warn_about_a_value_graph_has" {
  command = plan

  variables {
    sla_policies = {
      "Every value" = merge(var.sound, { set_criteria = [
        { property = "classification", values = ["unknown", "falsePositive", "truePositive", "informationalExpectedActivity"] },
        { property = "determination", values = [
          "unknown", "apt", "malware", "securityPersonnel", "securityTesting", "unwantedSoftware", "other", "multiStagedAttack", "compromisedAccount",
          "phishing", "maliciousUserActivity", "notMalicious", "notEnoughDataToValidate", "confirmedActivity", "lineOfBusinessApplication",
        ] },
        { property = "priority", values = ["veryLow", "low", "medium", "high", "critical"] },
        { property = "severity", values = ["unknown", "Informational", "low", "medium", "HIGH"] },
        { property = "status", values = ["new", "Open", "Closed", "ABCDEF01-2345-6789-abcd-ef0123456789"] },
      ] })
    }
  }

  assert {
    condition     = length(local.unknown_values) == 6 && alltrue([for values in local.unknown_values : values == ""])
    error_message = "A documented value should not be warned about in any capitals, nor a status by its name or its id."
  }
}

run "warns_about_a_timer_that_is_never_used" {
  command = plan

  variables {
    sla_policies = {
      "Hidden" = merge(var.sound, { timers = [
        { filters = var.high, breach_threshold_in_minutes = 60 },
        { filters = [{ property = "priority", values = ["Low"] }], breach_threshold_in_minutes = 90 },
        { filters = [{ all = var.high }], breach_threshold_in_minutes = 120 },
      ] })
    }
  }

  expect_failures = [check.timers_can_be_reached]

  assert {
    condition     = local.hidden_timers == ["sla_policies[\"Hidden\"].timers[2]"]
    error_message = "A timer with the same filters as one before it should be named."
  }
}
