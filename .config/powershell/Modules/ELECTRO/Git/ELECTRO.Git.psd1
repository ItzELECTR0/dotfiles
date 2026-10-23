@{
    RootModule = 'ELECTRO.Git.psm1'
    ModuleVersion = '0.0.1'
    GUID = 'c3d4969c-b429-45d8-9a9b-f319e63c78b5'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = "ELECTRO's git tools"
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @('ELECTRO.Core')
    FunctionsToExport = @('Start-Git-Commit', 'Start-Git-Clone', 'Start-Git-Merge', 'Switch-Git-Origin', 'Start-Git-Pull', 'Start-Git-Push', 'Start-Git-Status', 'Start-Git-Checkout')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
