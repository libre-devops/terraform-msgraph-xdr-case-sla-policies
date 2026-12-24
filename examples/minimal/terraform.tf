terraform {
  required_version = ">= 1.17.0, < 2.0.0"

  required_providers {
    msgraph = {
      source  = "Microsoft/msgraph"
      version = ">= 0.6.0, < 1.0.0"
    }
  }

  backend "azurerm" {}
}
