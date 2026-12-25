# check blocks run after every plan and apply and warn, without blocking, about what works but is
# probably not what was meant. What cannot work is refused by the preconditions in main.tf.

locals {
  # The checks of every policy in one map, because one warning names them all.
  all_checks = merge([for name, checks in local.checks : { for at, c in checks : "sla_policies[\"${name}\"].${at}" => c }]...)

  unknown_properties = {
    for at, c in local.all_checks : at => c.property
    if !startswith(c.property, "customFields.") && trimspace(c.property) != "" && !contains(keys(local.properties), c.property)
  }

  unknown_values = {
    for at, c in local.all_checks : at => join(", ", [
      for value in c.values : value
      if value != null && !contains([for known in local.known_values[c.property] : lower(known)], lower(value)) && !(c.property == "status" && can(regex("^(?i)[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$", value)))
    ])
    if !startswith(c.property, "customFields.") && contains(keys(local.known_values), c.property)
  }

  # What the two warnings about those say. Terraform does not show a message that has anything sensitive in
  # it, and warns about that on every plan and apply, also when nothing is wrong. So if something in it is, the
  # message names the places alone. nonsensitive() stands around the whole choice, because a conditional
  # takes the marks of both of its sides.
  found_properties = join("; ", [for at, property in local.unknown_properties : "${at}: ${property}"])
  found_values     = join("; ", [for at, values in local.unknown_values : "${at}: ${values}" if values != ""])
  property_warning = nonsensitive("Graph is not known to take these properties, so check the spelling. A custom field is written customFields.<key>. ${issensitive(local.found_properties) ? join("; ", keys(local.unknown_properties)) : local.found_properties}.")
  value_warning    = nonsensitive("Defender is not known to match these values, so check the spelling. A status is New, Open or Closed, or the id of one that the tenant has added. ${issensitive(local.found_values) ? join("; ", [for at, values in local.unknown_values : at if values != ""]) : local.found_values}.")

  # Only the places of the timers, so nonsensitive() gives nothing away here either. The default timer has no
  # filters.
  hidden_timers = nonsensitive(flatten([
    for name, timers in local.timers : [
      for i, timer in timers : "sla_policies[\"${name}\"].timers[${i}]"
      if i > 0 && timer.filters != null && contains([for earlier in slice(timers, 0, i) : jsonencode(earlier.filters)], jsonencode(timer.filters))
    ]
  ]))
}

# Graph refuses a property it does not know, and may know more by now than the table in locals.tf.
check "properties_are_known" {
  assert {
    condition     = length(local.unknown_properties) == 0
    error_message = local.property_warning
  }
}

# Graph stores a value it has never heard of, and then the check never matches. This and the next condition look
# at the text of their own message, so that what is not known yet leaves both for the apply. With the
# message alone unknown, Terraform warns that something is wrong and cannot say what.
check "values_are_known" {
  assert {
    condition     = local.found_values == ""
    error_message = local.value_warning
  }
}

# The first timer whose filters match a case times it, so a later one with the same filters is never
# used.
check "timers_can_be_reached" {
  assert {
    condition     = join(", ", local.hidden_timers) == ""
    error_message = "These timers have the same filters as one before them, so they are never used: ${join(", ", local.hidden_timers)}."
  }
}
