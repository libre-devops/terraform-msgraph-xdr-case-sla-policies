terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    msgraph = {
      source = "Microsoft/msgraph"
      # 0.5.0 sends a criteria block whole when part of it changes, where Graph would otherwise replace
      # it with the part, and 0.6.0 is the floor the other libre-devops msgraph modules use. CI
      # validates and tests on it.
      version = ">= 0.6.0, < 1.0.0"
    }
  }
}
