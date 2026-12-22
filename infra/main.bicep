// ============================================================================
// Main Orchestrator — Azure Disk Performance Monitoring POC
// ============================================================================
// Subscription: e62428e7-08dd-4bc2-82e2-2c51586d9105
// ============================================================================

targetScope = 'subscription'

// ======================== Parameters ========================

@description('Azure region')
param location string = 'eastus2'

@description('Environment name')
param environment string = 'poc'

@description('Project name')
param project string = 'diskmon'

@description('Admin SSH public key for Linux VMs')
@secure()
param adminSshPublicKey string

@description('Admin password for Windows VMs')
@secure()
param adminPassword string

@description('Deployment timestamp for unique naming')
param deploymentTimestamp string = utcNow('yyyyMMddHHmm')

@description('Enable deletion lock to prevent accidental resource group deletion')
param enableDeletionLock bool = true

@description('Benchmark data disk capacity in GiB. 64 GiB maps to lower-cost P6/E6/S6 tiers.')
@minValue(64)
param benchmarkDiskSizeGb int = 64

@description('Enable daily auto-shutdown for benchmark VMs to reduce idle compute cost')
param enableVmAutoShutdown bool = true

@description('Daily VM shutdown time in HHMM 24-hour format')
param vmAutoShutdownTime string = '1900'

@description('Windows time zone ID for VM auto-shutdown')
param vmAutoShutdownTimeZone string = 'UTC'

// ======================== Variables ========================

var commonTags = {
  'project': project
  'environment': environment
  'cost-center': 'platform-engineering'
  'owner': 'disk-monitoring-team'
  'created-by': 'bicep-iac'
  'created-date': deploymentTimestamp
  'purpose': 'disk-performance-monitoring-poc'
  'subscription-id': 'e62428e7-08dd-4bc2-82e2-2c51586d9105'
}

var rgName = 'rg-${project}-${environment}-${location}'

// ======================== Resource Group ========================

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: rgName
  location: location
  tags: commonTags
}

// ======================== Networking ========================

module network 'modules/network.bicep' = {
  name: 'deploy-network'
  scope: rg
  params: {
    location: location
    tags: commonTags
    vnetName: 'vnet-${project}-${environment}-${location}'
    subnetName: 'snet-${project}-vms-${environment}'
    addressPrefix: '10.200.0.0/16'
    subnetPrefix: '10.200.1.0/24'
  }
}

// ======================== Log Analytics ========================

module logAnalytics 'modules/log-analytics.bicep' = {
  name: 'deploy-log-analytics'
  scope: rg
  params: {
    location: location
    tags: commonTags
    workspaceName: 'law-${project}-${environment}-${location}'
    retentionDays: 30
    dailyCapGb: 1
  }
}

// ======================== Data Collection Rule ========================

module dcr 'modules/dcr.bicep' = {
  name: 'deploy-dcr'
  scope: rg
  params: {
    location: location
    tags: commonTags
    dcrName: 'dcr-${project}-perf-${environment}'
    workspaceId: logAnalytics.outputs.workspaceId
  }
}

// ======================== Grafana ========================

module grafana 'modules/grafana.bicep' = {
  name: 'deploy-grafana'
  scope: rg
  params: {
    location: location
    tags: commonTags
    grafanaName: 'grafana-${project}-${environment}'
    workspaceId: logAnalytics.outputs.workspaceId
  }
}

// ======================== Resource Lock ========================

module resourceLock 'modules/resource-lock.bicep' = {
  name: 'deploy-resource-lock'
  scope: rg
  params: {
    enableLock: enableDeletionLock
    tags: commonTags
  }
}

// ======================== Virtual Machines ========================

// VM 1: Linux FIO host for all Linux disk benchmarks
module vmDsv5_01 'modules/vm-linux.bicep' = {
  name: 'deploy-vm-dsv5-01'
  scope: rg
  params: {
    location: location
    tags: commonTags
    vmName: 'vm-${project}-dsv5-01'
    vmSize: 'Standard_D4s_v5'
    subnetId: network.outputs.subnetId
    adminSshPublicKey: adminSshPublicKey
    dcrId: dcr.outputs.dcrId
    workspaceId: logAnalytics.outputs.workspaceId
    vmFamily: 'D-series'
    vmPurpose: 'consolidated-linux-fio-benchmark-host'
    zone: '1'
    ultraSSDEnabled: true
  }
}

// VM 2: Windows DiskSpd host
module vmDsv5_03_win 'modules/vm-windows.bicep' = {
  name: 'deploy-vm-dsv5-03'
  scope: rg
  params: {
    location: location
    tags: commonTags
    vmName: 'vm-${project}-dsv5-03'
    vmSize: 'Standard_D2s_v5'
    subnetId: network.outputs.subnetId
    adminPassword: adminPassword
    dcrId: dcr.outputs.dcrId
    workspaceId: logAnalytics.outputs.workspaceId
    vmFamily: 'D-series'
    vmPurpose: 'windows-diskspd-comparison'
  }
}

// ======================== VM Auto-shutdown ========================

module shutdownDsv5_01 'modules/vm-auto-shutdown.bicep' = {
  name: 'shutdown-vm-dsv5-01'
  scope: rg
  params: {
    enabled: enableVmAutoShutdown
    vmName: vmDsv5_01.outputs.vmName
    vmId: vmDsv5_01.outputs.vmId
    dailyShutdownTime: vmAutoShutdownTime
    timeZoneId: vmAutoShutdownTimeZone
  }
}

module shutdownDsv5_03Win 'modules/vm-auto-shutdown.bicep' = {
  name: 'shutdown-vm-dsv5-03'
  scope: rg
  params: {
    enabled: enableVmAutoShutdown
    vmName: vmDsv5_03_win.outputs.vmName
    vmId: vmDsv5_03_win.outputs.vmId
    dailyShutdownTime: vmAutoShutdownTime
    timeZoneId: vmAutoShutdownTimeZone
  }
}

// ======================== Managed Data Disks ========================

// Disk 1: Premium SSD P6 (64 GiB default) → consolidated Linux host
module diskDsv5_01_premSsd 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-dsv5-01-premssd'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-dsv5-01-premssd-${benchmarkDiskSizeGb}'
    diskSku: 'Premium_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    vmName: 'vm-${project}-dsv5-01'
    lun: 0
    diskTypeLabel: 'Premium SSD'
    diskTierLabel: 'P6'
  }
}

// Disk 2: Standard SSD E6 (64 GiB default) → consolidated Linux host
module diskDsv5_01_stdSsd 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-dsv5-01-stdssd'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-dsv5-01-stdssd-${benchmarkDiskSizeGb}'
    diskSku: 'StandardSSD_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    vmName: 'vm-${project}-dsv5-01'
    lun: 1
    diskTypeLabel: 'Standard SSD'
    diskTierLabel: 'E6'
  }
}

// Disk 3: Premium SSD P6 (64 GiB default) → consolidated Linux host
module diskDsv5_02_premSsd 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-dsv5-02-premssd'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-dsv5-02-premssd-${benchmarkDiskSizeGb}'
    diskSku: 'Premium_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    vmName: 'vm-${project}-dsv5-01'
    lun: 0
    diskTypeLabel: 'Premium SSD'
    diskTierLabel: 'P6'
  }
}

// Disk 4: Standard HDD S6 (64 GiB default) → consolidated Linux host
module diskDsv5_02_stdHdd 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-dsv5-02-stdhdd'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-dsv5-02-stdhdd-${benchmarkDiskSizeGb}'
    diskSku: 'Standard_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    vmName: 'vm-${project}-dsv5-01'
    lun: 1
    diskTypeLabel: 'Standard HDD'
    diskTierLabel: 'S6'
  }
}

// Disk 5: Premium SSD v2 (64 GiB default, 3000 IOPS, 125 MBps) → consolidated Linux host
module diskEsv5_01_premSsdV2 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-esv5-01-premssdv2'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-esv5-01-premssdv2-${benchmarkDiskSizeGb}'
    diskSku: 'PremiumV2_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    diskIops: 3000
    diskMbps: 125
    vmName: 'vm-${project}-dsv5-01'
    lun: 0
    diskTypeLabel: 'Premium SSD v2'
    diskTierLabel: 'Custom'
    zone: '1'
  }
}

// Disk 6: Ultra Disk (64 GiB default, 3000 IOPS, 125 MBps) → consolidated Linux host
module diskLsv3_01_ultra 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-lsv3-01-ultra'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-lsv3-01-ultra-${benchmarkDiskSizeGb}'
    diskSku: 'UltraSSD_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    diskIops: 3000
    diskMbps: 125
    vmName: 'vm-${project}-dsv5-01'
    lun: 0
    diskTypeLabel: 'Ultra Disk'
    diskTierLabel: 'Custom'
    zone: '1'
  }
}

// Disk 7: Premium SSD P6 (64 GiB default) → consolidated Linux host
module diskLsv3_01_premSsd 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-lsv3-01-premssd'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-lsv3-01-premssd-${benchmarkDiskSizeGb}'
    diskSku: 'Premium_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    vmName: 'vm-${project}-dsv5-01'
    lun: 1
    diskTypeLabel: 'Premium SSD'
    diskTierLabel: 'P6'
  }
}

// Disk 8: Premium SSD P6 (64 GiB default) → vm-dsv5-03 (Windows)
module diskDsv5_03_premSsd 'modules/managed-disk.bicep' = {
  name: 'deploy-disk-dsv5-03-premssd'
  scope: rg
  params: {
    location: location
    tags: commonTags
    diskName: 'disk-${project}-dsv5-03-premssd-${benchmarkDiskSizeGb}'
    diskSku: 'Premium_LRS'
    diskSizeGb: benchmarkDiskSizeGb
    vmName: 'vm-${project}-dsv5-03'
    lun: 0
    diskTypeLabel: 'Premium SSD'
    diskTierLabel: 'P6'
  }
}

// ======================== Outputs ========================

output resourceGroupName string = rg.name
output logAnalyticsWorkspaceId string = logAnalytics.outputs.workspaceId
output logAnalyticsWorkspaceName string = logAnalytics.outputs.workspaceName
output grafanaEndpoint string = grafana.outputs.grafanaEndpoint
output dcrId string = dcr.outputs.dcrId
output vnetName string = network.outputs.vnetName
output deletionLockEnabled bool = resourceLock.outputs.lockEnabled
