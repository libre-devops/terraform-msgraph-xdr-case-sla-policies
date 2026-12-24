# The YAML the examples recommend, planned with a mocked provider: decoded, passed straight into the
# module, and accepted by its checks. No cloud, no credentials.

mock_provider "msgraph" {}

run "minimal_example" {
  command = plan

  module {
    source = "./examples/minimal"
  }

  assert {
    condition     = { for name, policy in output.sla_policies : name => [policy.case_type, policy.enabled] } == { "High severity incident response" = ["incidentCase", true] }
    error_message = "The minimal example should create the one policy its file has."
  }
}

run "complete_example" {
  command = plan

  module {
    source = "./examples/complete"
  }

  assert {
    condition = { for name, policy in output.sla_policies : name => [policy.case_type, policy.enabled] } == {
      "Detection change"                = ["genericCase", false]
      "Threat hunt request"             = ["genericCase", true]
      "Incident pick-up"                = ["incidentCase", true]
      "Incident resolution by severity" = ["incidentCase", true]
    }
    error_message = "Every file's policies should reach the module, and only the one that says so should be off."
  }
}

# Straight from yamldecode, with every key, property and operator the schema allows.
run "every_key" {
  command = plan

  variables {
    sla_policies = yamldecode(file("tests/fixtures/valid/every-key.yaml")).sla_policies
  }

  assert {
    condition     = keys(msgraph_resource.sla_policy) == ["Every key", "Least there can be", "Not for incidents"]
    error_message = "Each policy in the file should reach the module."
  }

  assert {
    condition     = length(setsubtract(keys(local.properties), [for c in local.all_checks : c.property])) + length(setsubtract(local.operators, [for c in local.all_checks : c.operator])) == 0
    error_message = "The file should use every property and every operator the module has, so that the schema is known to allow them."
  }

  assert {
    condition = jsonencode(msgraph_resource.sla_policy["Every key"].body.exitCriteria) == jsonencode({
      logicalOperator = "or"
      conditions = [
        { "@odata.type" = "#microsoft.graph.security.caseManagement.slaPolicyCondition", property = "status", operator = "equals", values = ["Closed"] },
        {
          "@odata.type"   = "#microsoft.graph.security.caseManagement.slaPolicyCriteriaBlock"
          logicalOperator = "and"
          conditions = [
            { "@odata.type" = "#microsoft.graph.security.caseManagement.slaPolicyCondition", property = "assignedTo", operator = "isNotEmpty", values = [] },
            { "@odata.type" = "#microsoft.graph.security.caseManagement.slaPolicyCondition", property = "tags", operator = "contains", values = ["Handed over"] },
          ]
        },
      ]
    })
    error_message = "Criteria in the file should reach Graph as blocks."
  }

  assert {
    condition     = jsonencode([for timer in msgraph_resource.sla_policy["Every key"].body.timers : [timer.order, timer.isDefault, timer.warningThresholdInMinutes, timer.breachThresholdInMinutes]]) == jsonencode([[0, false, 3, 5], [1, false, null, 60], [2, false, null, 90], [3, true, 240, 480]])
    error_message = "Timers in the file should reach Graph in order, with the default one last."
  }
}

# The schema refuses these files, and the plan reads what is empty in them as left out, as the README says.
run "what_the_schema_refuses_and_the_plan_takes" {
  command = plan

  variables {
    sla_policies = { for file in ["key-empty", "values-empty"] : file => yamldecode(file("tests/fixtures/broken/${file}.yaml")).sla_policies["Broken"] }
  }

  assert {
    condition     = msgraph_update_resource.optional_parts["key-empty"].body.setCriteria == null && length(msgraph_update_resource.optional_parts["values-empty"].body.setCriteria.conditions[0].values) == 0
    error_message = "A key and a list of values that are left empty should count as left out."
  }
}

run "a_file_without_policies" {
  command = plan

  variables {
    sla_policies = yamldecode(file("tests/fixtures/broken/no-policies.yaml")).sla_policies
  }

  assert {
    condition     = length(msgraph_resource.sla_policy) == 0
    error_message = "A file without policies should count as none."
  }
}

# The two sets of rules are written twice, in locals.tf and in the schema, so they are compared here.
run "the_schema_and_the_module_agree" {
  command = plan

  assert {
    condition     = jsondecode(file("schema/sla-policies.schema.json"))["$defs"].check.properties.property.anyOf[0].enum == keys(local.properties)
    error_message = "The schema and the module should know the same properties."
  }

  assert {
    condition     = toset(jsondecode(file("schema/sla-policies.schema.json"))["$defs"].check.properties.operator.enum) == toset(local.operators)
    error_message = "The schema and the module should know the same operators."
  }

  assert {
    condition = {
      for entry in flatten([
        for rule in jsondecode(file("schema/sla-policies.schema.json"))["$defs"].check.allOf : [
          for property in rule.if.properties.property.enum : { property = property, operators = join(" ", sort(rule.then.properties.operator.enum)) }
        ] if can(rule.if.properties.property)
      ]) : entry.property => entry.operators
    } == { for name, property in local.properties : name => join(" ", sort(local.operators_by_kind[property.kind])) }
    error_message = "The schema and the module should allow each property the same operators."
  }

  assert {
    condition     = jsondecode(file("schema/sla-policies.schema.json"))["$defs"].no_incident_properties.items.properties.property.not.enum == [for name, property in local.properties : name if property.incident_only]
    error_message = "The schema and the module should keep the same properties to incident cases."
  }

  assert {
    condition     = toset(flatten([for rule in jsondecode(file("schema/sla-policies.schema.json"))["$defs"].check.allOf : rule.if.properties.operator.enum if can(rule.if.properties.operator)])) == toset(local.valueless_operators)
    error_message = "The schema and the module should give the same operators no values."
  }
}

run "the_schema_stops_where_the_module_does" {
  command = plan

  assert {
    condition = jsonencode([
      for schema in [jsondecode(file("schema/sla-policies.schema.json"))] : {
        breach      = [for timer in [schema["$defs"].policy.properties.timers.items, schema["$defs"].policy.properties.default_timer] : timer.properties.breach_threshold_in_minutes.minimum]
        description = schema["$defs"].policy.properties.description.maxLength
        name        = keys(schema.properties.sla_policies.patternProperties)
        policies    = schema.properties.sla_policies.maxProperties
        timers      = schema["$defs"].policy.properties.timers.maxItems
        warning     = [for timer in [schema["$defs"].policy.properties.timers.items, schema["$defs"].policy.properties.default_timer] : timer.properties.warning_threshold_in_minutes.minimum]
      }
      ]) == jsonencode([{
        breach      = [local.limits.breach_minutes, local.limits.breach_minutes]
        description = local.limits.description_length
        name        = ["^(?=.*\\S).{1,${local.limits.name_length}}$"]
        policies    = local.limits.policies
        timers      = local.limits.timers - 1
        warning     = [local.limits.warning_minutes, local.limits.warning_minutes]
    }])
    error_message = "The schema and the module should have the same limits."
  }
}

run "the_schema_asks_for_what_the_module_does" {
  command = plan

  variables {
    sla_policies = { "Empty" = { timers = [{}] } }
  }

  expect_failures = [terraform_data.case_type]

  assert {
    condition = [for problem in local.problems["Empty"] : split(" ", problem)[0]] == flatten([
      for policy in [jsondecode(file("schema/sla-policies.schema.json"))["$defs"].policy] : concat(sort(policy.required), [for key in sort(policy.properties.timers.items.required) : "timers[0].${key}"])
    ])
    error_message = "The schema should require the keys that the module calls missing."
  }
}
