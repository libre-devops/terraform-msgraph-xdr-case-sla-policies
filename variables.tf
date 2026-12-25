variable "api_version" {
  description = <<DESC
Microsoft Graph API version for every call. SLA policies are beta only, so the default is beta; move
to v1.0 when Microsoft promotes the API. Changing it replaces no policy.
DESC
  type        = string
  default     = "beta"
  nullable    = false

  validation {
    condition     = contains(["beta", "v1.0"], var.api_version)
    error_message = "api_version must be beta or v1.0."
  }
}

variable "ignore_missing_property" {
  description = <<DESC
Whether a property this module sends, and Graph returns empty or leaves out, counts as unchanged. With
true, a plan does not show a part of a policy that someone cleared in the portal. Set true only if Graph
leaves out something it was sent, which with false shows a change on every plan.
DESC
  type        = bool
  default     = false
  nullable    = false
}

variable "retry_error_message_regex" {
  description = <<DESC
Regular expressions for answers from Graph to retry on, beyond the errors the provider always retries
(408, 429 and 5xx). Null or an empty list retries only those. The provider tests them against every answer,
one that worked included, with its address and body, so match the words of one error. A 404 cannot be one: it
is how Graph says that a policy is gone. They are used for the update that sets or clears a policy's optional
parts, and for its reads. The calls that create, change and delete a policy are not retried on these.
DESC
  type        = list(string)
  default     = null

  validation {
    # regexall fails on a null and on something that is not a regular expression. (?m) because the text holds
    # several answers, and ^ has to match where each of them starts.
    condition = alltrue([
      for expression in coalesce(var.retry_error_message_regex, []) : try(length(regexall("(?m)${expression}", local.answers_not_to_retry)) == 0, false)
    ])
    error_message = "One of retry_error_message_regex is not a regular expression, or also matches an answer that worked or a 404, which is how Graph says that a policy is gone. The provider would then send that call again until its timeout. Match the words of one error, such as \"temporarily unavailable\"."
  }
}

variable "sla_policies" {
  description = <<DESC
SLA policies, keyed by display name. A name is unique in the tenant, ignoring capitals, and has 150
characters at most. A new name or a new case_type deletes the policy and creates another, with a new
id.

Every policy needs case_type, exit_criteria and default_timer. The type has them as optional so that one
plan can name everything that is missing. Terraform drops a key it does not know without a word, so check
the spelling: a misspelt set_criteria covers every case of the type.

- case_type: the cases the policy is for: incidentCase, genericCase or exposureCase. Not every tenant
  has exposureCase.
- description: up to 5,000 characters.
- enabled: false marks the policy as inactive. Defender was seen to put an inactive policy on new
  cases all the same, so to keep one off them, take it out or narrow its set_criteria.
- set_criteria: which cases the policy covers. The time starts when a case meets them. Default every
  case of the type.
- exit_criteria: when the policy ends for a case.
- pause_criteria: the time stops while a case matches these. Default it never stops.
- reset_time_on_recalculation: what happens when a case stops matching its timer and matches another of
  the policy, as when its severity changes. It then takes that timer's limit: false keeps the time that
  has passed, true starts from zero. Left out, it goes on with the limit it had.
- timers: thresholds for some of the cases, up to 14 timers, each with filters. They are tried in order,
  and the first whose filters match a case times it.
- default_timer: thresholds for a case no other timer matches.

Every timer needs breach_threshold_in_minutes, a whole number, 5 or more. warning_threshold_in_minutes is
3 or more and comes before the breach; leave it out for no warning.

Criteria and filters are lists whose every item must match. An item is one check, or one group: any,
where one of its items is enough, or all, where every one must match. A group holds checks. It can
also hold groups when it is the only item of its list, because Graph takes two levels.
A check has a property, an operator (default equals, or anyOf for a property that holds a list) and
values to compare with, which changed, isEmpty and isNotEmpty do not take. One matching value is enough.
A status is New, Open or Closed, which are sent as their ids, or the id of one that the tenant has added.
A custom field is customFields.<key>.
DESC
  type = map(object({
    case_type   = optional(string)
    description = optional(string)
    enabled     = optional(bool, true)
    # Terraform has no recursive types, so the levels are written out: an item, an item in its group,
    # and an item in a group in that. What a group holds below that is only counted, to refuse it.
    set_criteria = optional(list(object({
      property = optional(string), operator = optional(string), values = optional(list(string))
      any = optional(list(object({
        property = optional(string), operator = optional(string), values = optional(list(string))
        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
      })))
      all = optional(list(object({
        property = optional(string), operator = optional(string), values = optional(list(string))
        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
      })))
    })))
    exit_criteria = optional(list(object({
      property = optional(string), operator = optional(string), values = optional(list(string))
      any = optional(list(object({
        property = optional(string), operator = optional(string), values = optional(list(string))
        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
      })))
      all = optional(list(object({
        property = optional(string), operator = optional(string), values = optional(list(string))
        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
      })))
    })))
    pause_criteria = optional(list(object({
      property = optional(string), operator = optional(string), values = optional(list(string))
      any = optional(list(object({
        property = optional(string), operator = optional(string), values = optional(list(string))
        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
      })))
      all = optional(list(object({
        property = optional(string), operator = optional(string), values = optional(list(string))
        any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
      })))
    })))
    reset_time_on_recalculation = optional(bool)
    timers = optional(list(object({
      filters = optional(list(object({
        property = optional(string), operator = optional(string), values = optional(list(string))
        any = optional(list(object({
          property = optional(string), operator = optional(string), values = optional(list(string))
          any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
          all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        })))
        all = optional(list(object({
          property = optional(string), operator = optional(string), values = optional(list(string))
          any      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
          all      = optional(list(object({ property = optional(string), operator = optional(string), values = optional(list(string)), any = optional(list(object({}))), all = optional(list(object({}))) })))
        })))
      })))
      breach_threshold_in_minutes  = optional(number)
      warning_threshold_in_minutes = optional(number)
    })), [])
    default_timer = optional(object({
      breach_threshold_in_minutes  = optional(number)
      warning_threshold_in_minutes = optional(number)
    }))
  }))
  default  = {}
  nullable = false
}

variable "timeouts" {
  description = <<DESC
Timeouts for each policy's create, read, update and delete, as Go durations such as 5m. Unset keys use
the provider's defaults. Give create and update a minute or more: the provider waits about ten seconds after
each before it stores the result. A plan reads each policy with the read timeout of the last apply: if that
proves too short, set a longer one and run terraform apply -refresh=false once.
DESC
  type = object({
    create = optional(string)
    delete = optional(string)
    read   = optional(string)
    update = optional(string)
  })
  default  = {}
  nullable = false
}
