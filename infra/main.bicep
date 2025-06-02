targetScope = 'subscription'

@minLength(1)
@maxLength(64)
@description('Name which is used to generate a short unique hash for each resource')
param name string

@minLength(1)
@description('Primary location for all resources')
param location string

@description('Id of the user or app to assign application roles')
param principalId string = ''

@description('Flag to decide where to create OpenAI role for current user')
param createRoleForUser bool = true

param acaExists bool = false

// Parameters for the Azure OpenAI resource:
param openAiResourceName string = ''
param openAiResourceGroupName string = ''
@minLength(1)
@description('Location for the OpenAI resource')
// Look for the desired model in availability table. Default model is gpt-4o-mini:
// https://learn.microsoft.com/azure/ai-services/openai/concepts/models#standard-deployment-model-availability
@allowed([
  'eastus'
  'swedencentral'
])
@metadata({
  azd: {
    type: 'location'
  }
})
param openAiResourceLocation string
param openAiSkuName string = ''
param openAiApiVersion string = '' // Used by the SDK in the app code
param disableKeyBasedAuth bool = true

// Parameters for the specific Azure OpenAI deployment:
param openAiDeploymentName string // Set in main.parameters.json
param openAiModelName string // Set in main.parameters.json
param openAiModelVersion string // Set in main.parameters.json
param openAiDeploymentCapacity int // Set in main.parameters.json
param openAiDeploymentSkuName string // Set in main.parameters.json

@description('Flag to decide whether to create Azure OpenAI instance or not')
param createAzureOpenAi bool // Set in main.parameters.json

@description('Azure OpenAI endpoint to use. If provided, no Azure OpenAI instance will be created.')
param openAiEndpoint string = ''

param onlineExperimentWorkspaceLocation string = 'eastus2' // Currently Experiment Workspace only has presense in eastus2

var resourceToken = toLower(uniqueString(subscription().id, name, location))
var tags = { 'azd-env-name': name }

resource resourceGroup 'Microsoft.Resources/resourceGroups@2021-04-01' = {
  name: '${name}-rg'
  location: location
  tags: tags
}

resource openAiResourceGroup 'Microsoft.Resources/resourceGroups@2021-04-01' existing = if (!empty(openAiResourceGroupName)) {
  name: !empty(openAiResourceGroupName) ? openAiResourceGroupName : resourceGroup.name
}

var prefix = '${name}-${resourceToken}'

module openAi 'core/ai/cognitiveservices.bicep' = if (createAzureOpenAi) {
  name: 'openai'
  scope: openAiResourceGroup
  params: {
    name: !empty(openAiResourceName) ? openAiResourceName : '${resourceToken}-cog'
    location: !empty(openAiResourceLocation) ? openAiResourceLocation : location
    tags: tags
    disableLocalAuth: disableKeyBasedAuth
    sku: {
      name: !empty(openAiSkuName) ? openAiSkuName : 'S0'
    }
    deployments: [
      {
        name: openAiDeploymentName
        model: {
          format: 'OpenAI'
          name: openAiModelName
          version: openAiModelVersion
        }
        sku: {
          name: openAiDeploymentSkuName
          capacity: openAiDeploymentCapacity
        }
      }
    ]
  }
}

// Provision Log Analytics workspace, App Insights, Storage Account and Data Export Rule
module logAnalyticsWorkspace 'core/monitor/loganalytics.bicep' = {
  name: 'loganalytics'
  scope: resourceGroup
  params: {
    name: '${prefix}-loganalytics'
    location: location
    tags: tags
  }
}

// Allow pipeline access to Log Analytics workspace
module logAnalyticsRole 'core/security/role.bicep' = if (!createRoleForUser) {
  scope: resourceGroup
  name: 'log-analytics-role-pipeline'
  params: {
    principalId: principalId
    roleDefinitionId: '92aaf0da-9dab-42b6-94a3-d43ce8d16293' // Log Analytics Contributor
    principalType: 'ServicePrincipal'
  }
}

module appInsights 'core/monitor/appinsights.bicep' = {
  name: 'appinsights'
  scope: resourceGroup
  params: {
    name: '${prefix}-appinsights'
    logAnalyticsWorkspaceName: logAnalyticsWorkspace.outputs.name
    location: location
    tags: tags
  }
}

module storageAccount 'core/storage/storage.bicep' = {
  name: 'storage'
  scope: resourceGroup
  params: {
    location: location
    storageAccountName: '${resourceToken}storage'
    storageAccountType: 'Standard_LRS'
  }
}

// Container apps host (including container registry)
module containerApps 'core/host/container-apps.bicep' = {
  name: 'container-apps'
  scope: resourceGroup
  params: {
    name: 'app'
    location: location
    tags: tags
    containerAppsEnvironmentName: '${prefix}-containerapps-env'
    containerRegistryName: '${replace(prefix, '-', '')}registry'
    logAnalyticsWorkspaceName: logAnalyticsWorkspace.outputs.name
  }
}

// Container app frontend
module aca 'aca.bicep' = {
  name: 'aca'
  scope: resourceGroup
  params: {
    name: replace('${take(prefix,19)}-ca', '--', '-')
    location: location
    tags: tags
    identityName: '${prefix}-id-aca'
    containerAppsEnvironmentName: containerApps.outputs.environmentName
    containerRegistryName: containerApps.outputs.registryName
    openAiDeploymentName: openAiDeploymentName
    openAiEndpoint: createAzureOpenAi ? openAi.outputs.endpoint : openAiEndpoint
    openAiApiVersion: openAiApiVersion
    exists: acaExists
    appInsightsConnectionString: appInsights.outputs.appInsightsConnectionString
    appConfigurationEndpoint: appConfig.outputs.endpoint
  }
}

// Allow app backend and pipeline access to OpenAI
module openAiRoleUser 'core/security/role.bicep' = if (createRoleForUser && createAzureOpenAi) {
  scope: openAiResourceGroup
  name: 'openai-role-user'
  params: {
    principalId: principalId
    roleDefinitionId: '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd' // Cognitive Services OpenAI User
    principalType: 'User'
  }
}

module openAiRoleBackend 'core/security/role.bicep' = if (createAzureOpenAi) {
  scope: openAiResourceGroup
  name: 'openai-role-backend'
  params: {
    principalId: aca.outputs.SERVICE_ACA_IDENTITY_PRINCIPAL_ID
    roleDefinitionId: '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd' // Cognitive Services OpenAI User
    principalType: 'ServicePrincipal'
  }
}

module openAiRolePipeline 'core/security/role.bicep' = if (createAzureOpenAi && !createRoleForUser) {
  scope: openAiResourceGroup
  name: 'openai-role-pipeline'
  params: {
    principalId: principalId
    roleDefinitionId: '5e0bd9bd-7b93-4f28-af87-19fc36ad61bd' // Cognitive Services OpenAI User
    principalType: 'ServicePrincipal'
  }
}



// Provision App Configuration and experiment workspace
module appConfig 'core/config/appconfig.bicep' = {
  name: 'appconfig'
  scope: resourceGroup
  params: {
    location: location
    name: '${prefix}-appconfig'
    tags: tags
    appInsightsId: appInsights.outputs.appInsightsId
  }
}

module onlineExperimentWorkspace 'core/config/onlineexperimentworkspace.bicep' = {
  name: 'online-experiment-workspace'
  scope: resourceGroup
  params: {
    name: 'online-exp-${substring(resourceToken, 0, 10)}'
    location: onlineExperimentWorkspaceLocation
    tags: tags
    userPrincipalId: principalId
    createRoleForUser: createRoleForUser
    pipelineServicePrincipalId: principalId
    logAnalyticsWorkspaceName: logAnalyticsWorkspace.outputs.name
    storageAccountName: storageAccount.outputs.storageAccountName
    appConfigName: appConfig.outputs.name
  }
}

// Allow app backend and pipeline accesses to App Config
module appConfigAccess 'core/security/appconifg-access.bicep' = {
  scope: resourceGroup
  name: 'appconfig-role'
  params: {
    appConfigName: appConfig.outputs.name
    appPrincipalId: aca.outputs.SERVICE_ACA_IDENTITY_PRINCIPAL_ID
    userPrinicapId: principalId
    createRoleForUser: createRoleForUser
    pipelineServicePrincipalId: principalId
  }
}

// Allow online experiment workspace read access to storage
module logAnalyticsExpAccess 'core/security/role.bicep' = {
  scope: resourceGroup
  name: 'storage-account-exp-role'
  params: {
    principalId: onlineExperimentWorkspace.outputs.workspaceIdentityPrincipalId
    roleDefinitionId: '2a2b9908-6ea1-4ae2-8e65-a410df84e7d1' // Storage Blob Data Reader
    principalType: 'ServicePrincipal'
  }
}

// Allow online experiment workspace read access to log analytics workspace
module storageAccountExpAccess 'core/security/role.bicep' = {
  scope: resourceGroup
  name: 'log-analytics-exp-role'
  params: {
    principalId: onlineExperimentWorkspace.outputs.workspaceIdentityPrincipalId
    roleDefinitionId: '73c42c96-874c-492b-b04d-ab87d138a893' // Log Analytics Reader
    principalType: 'ServicePrincipal'
  }
}

// Provision summary rules aggregating data for experiment workspace
var ruleDefinitions = loadYamlContent('./la-summary-rules.yaml')
module summaryRules 'core/monitor/summaryrule.bicep' =  [ for (rule, i) in ruleDefinitions.summaryRules:  {
  name: 'loganalytics-summaryrule-${i}'
  scope: resourceGroup
  params: {
    location: location
    logAnalyticsWorkspaceName: logAnalyticsWorkspace.outputs.name
    summaryRuleName: rule.name
    description: rule.description
    query: rule.query
    binSize: rule.binSize // see choices at https://aka.ms/LogsSummaryRule#create-or-update-a-summary-rule
    destinationTable: rule.destinationTable
  }
  dependsOn: [
    logAnalyticsRole
  ]
} ]

module dataExportRule 'core/monitor/dataexports.bicep' = {
  name: 'loganalytics-dataexportrule'
  scope: resourceGroup
  params: {
    name: '${prefix}-dataexportrule'
    logAnalyticsWorkspaceName: logAnalyticsWorkspace.outputs.name
    storageAccountName: storageAccount.outputs.storageAccountName
    tables: [
      'AppEvents'
      'AppEvents_CL'
    ]
  }
  dependsOn: [
    summaryRules
  ]
}

output AZURE_LOCATION string = location
output AZURE_TENANT_ID string = tenant().tenantId

output AZURE_OPENAI_RESOURCE_GROUP string = openAiResourceGroup.name
output AZURE_OPENAI_RESOURCE_NAME string = openAi.outputs.name
output AZURE_OPENAI_CHAT_DEPLOYMENT string = openAiDeploymentName
output AZURE_OPENAI_API_VERSION string = openAiApiVersion
output AZURE_OPENAI_RESOURCE_LOCATION string = openAiResourceLocation
output AZURE_OPENAI_ENDPOINT string = createAzureOpenAi ? openAi.outputs.endpoint : openAiEndpoint

output SERVICE_ACA_IDENTITY_PRINCIPAL_ID string = aca.outputs.SERVICE_ACA_IDENTITY_PRINCIPAL_ID
output SERVICE_ACA_NAME string = aca.outputs.SERVICE_ACA_NAME
output SERVICE_ACA_URI string = aca.outputs.SERVICE_ACA_URI
output SERVICE_ACA_IMAGE_NAME string = aca.outputs.SERVICE_ACA_IMAGE_NAME

output AZURE_CONTAINER_ENVIRONMENT_NAME string = containerApps.outputs.environmentName
output AZURE_CONTAINER_REGISTRY_ENDPOINT string = containerApps.outputs.registryLoginServer
output AZURE_CONTAINER_REGISTRY_NAME string = containerApps.outputs.registryName

output APPLICATIONINSIGHTS_CONNECTION_STRING string = appInsights.outputs.appInsightsConnectionString
output APP_CONFIGURATION_ENDPOINT string = appConfig.outputs.endpoint

output LOG_ANALYTICS_WORKSPACE_NAME string = logAnalyticsWorkspace.outputs.name
output LOG_ANALYTICS_WORKSPACE_RESOURCE_GROUP string = resourceGroup.name
output LOG_ANALYTICS_WORKSPACE_LOCATION string = location

output ONLINE_EXPERIMENT_WORKSPACE_ENDPOINT string = onlineExperimentWorkspace.outputs.workspaceEndpoint

output CREATE_AZURE_OPENAI bool = createAzureOpenAi
output CREATE_ROLE_FOR_USER bool = createRoleForUser
