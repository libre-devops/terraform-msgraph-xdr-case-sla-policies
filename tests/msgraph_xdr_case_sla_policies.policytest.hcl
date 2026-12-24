policytest {
  targets = ["msgraph_xdr_case_sla_policies.policy.hcl"]
}

# What the module builds when only the required inputs are given.
resource "msgraph_resource" "module_defaults" {
  attrs = {
    url = "security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies"
    body = {
      displayName = "example"
      isActive    = true
      exitCriteria = {
        logicalOperator = "and"
        conditions = [{
          "@odata.type" = "#microsoft.graph.security.caseManagement.slaPolicyCondition"
          property      = "status"
          operator      = "equals"
          values        = ["Closed"]
        }]
      }
      timers = [{
        order                     = 0
        isDefault                 = true
        filters                   = null
        breachThresholdInMinutes  = 480
        warningThresholdInMinutes = null
      }]
    }
  }
}

# Switched off is said too.
resource "msgraph_resource" "switched_off" {
  attrs = {
    url  = "security/caseManagement/caseTypeConfigurations/genericCase/slaPolicies"
    body = { displayName = "example", isActive = false }
  }
}

# The address in capitals, with a slash.
resource "msgraph_resource" "active_left_out" {
  expect_failure = true
  attrs = {
    url  = "/Security/CaseManagement/CaseTypeConfigurations/genericCase/SlaPolicies"
    body = { displayName = "example" }
  }
}

# The provider does not send a null, so Graph gets the same as above.
resource "msgraph_resource" "active_null" {
  expect_failure = true
  attrs = {
    url  = "security/caseManagement/caseTypeConfigurations/incidentCase/slaPolicies"
    body = { displayName = "example", isActive = null }
  }
}

# A status of a case type is not an SLA policy, and neither is something that only ends like one.
resource "msgraph_resource" "case_status" {
  attrs = {
    url  = "security/caseManagement/caseTypeConfigurations/genericCase/statuses"
    body = { displayName = "example" }
  }
}

resource "msgraph_resource" "something_else" {
  attrs = {
    url  = "security/example/slaPolicies"
    body = { displayName = "example" }
  }
}
