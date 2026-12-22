// ============================================================================
// Module: VM Auto-shutdown Schedule
// ============================================================================

@description('Enable the VM auto-shutdown schedule')
param enabled bool = true

@description('VM name')
param vmName string

@description('VM resource ID')
param vmId string

@description('Daily shutdown time in HHMM 24-hour format')
param dailyShutdownTime string = '1900'

@description('Windows time zone ID for the shutdown schedule')
param timeZoneId string = 'UTC'

resource autoShutdown 'Microsoft.DevTestLab/schedules@2018-09-15' = if (enabled) {
  name: 'shutdown-computevm-${vmName}'
  location: resourceGroup().location
  properties: {
    status: 'Enabled'
    taskType: 'ComputeVmShutdownTask'
    dailyRecurrence: {
      time: dailyShutdownTime
    }
    timeZoneId: timeZoneId
    targetResourceId: vmId
    notificationSettings: {
      status: 'Disabled'
      timeInMinutes: 30
    }
  }
}

output scheduleName string = enabled ? autoShutdown.name : ''