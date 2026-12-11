@{
    # This script prints its report to the console in colour, which is the point
    # of the tool, so the Write-Host rule is switched off here.
    ExcludeRules = @('PSAvoidUsingWriteHost')
}
