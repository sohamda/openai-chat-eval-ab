param appConfigName string
param appPrincipalId string
param userPrinicapId string
param createRoleForUser bool
param pipelineServicePrincipalId string

resource appConfig 'Microsoft.AppConfiguration/configurationStores@2023-03-01' existing = {
  name: appConfigName
}

@description('This is the built-in app configuration data reader role. See https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles#app-configuration-data-reader')
resource configStoreDataReaderDefinition 'Microsoft.Authorization/roleDefinitions@2018-01-01-preview' existing = {
  name: '516239f1-63e1-4d78-a4de-a74fb236a071' // App Configuration Data Reader
}

@description('This is the built-in app Configuration Data Owner role role. See https://learn.microsoft.com/en-us/azure/role-based-access-control/built-in-roles/integration#app-configuration-data-owner')
resource configStoreDataOwnerDefinition 'Microsoft.Authorization/roleDefinitions@2018-01-01-preview' existing = {
  name: '5ae67dd6-50cb-40e7-96ff-dc2bfa4b606b' // App Configuration Data Owner
}

resource appDataReaderRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(resourceGroup().id, appPrincipalId, configStoreDataReaderDefinition.id)
  scope: appConfig
  properties: {
    roleDefinitionId: configStoreDataReaderDefinition.id
    principalId: appPrincipalId
    principalType: 'ServicePrincipal'
  }
}

resource userDataOwnerRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (createRoleForUser) {
  name: guid(resourceGroup().id, userPrinicapId, configStoreDataOwnerDefinition.id)
  scope: appConfig
  properties: {
    roleDefinitionId: configStoreDataOwnerDefinition.id
    principalId: userPrinicapId
    principalType: 'User'
  }
}

resource pipelineDataOwnerRoleAssignment 'Microsoft.Authorization/roleAssignments@2022-04-01' = if (!createRoleForUser) {
  name: guid(resourceGroup().id, pipelineServicePrincipalId, configStoreDataOwnerDefinition.id)
  scope: appConfig
  properties: {
    roleDefinitionId: configStoreDataOwnerDefinition.id
    principalId: pipelineServicePrincipalId
    principalType: 'ServicePrincipal'
  }
}
