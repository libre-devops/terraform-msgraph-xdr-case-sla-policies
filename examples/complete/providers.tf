# The provider signs in from the environment: the ARM_* and OIDC variables in CI, or a service
# principal the Azure CLI is signed in as. That identity needs the Microsoft Graph application
# permission CaseManagement.ConfigManage.All.
provider "msgraph" {}
