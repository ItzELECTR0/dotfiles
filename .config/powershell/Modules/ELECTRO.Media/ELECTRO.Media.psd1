@{
    RootModule = 'ELECTRO.Media.psm1'
    ModuleVersion = '0.0.1'
    GUID = 'e92003f5-0e6b-42ab-a72f-19dd481b2caa'
    Author = 'ELECTRO'
    CompanyName = 'The ELECTRIS Project'
    Copyright = 'MIT License'
    Description = "ELECTRO's media tools"
    PowerShellVersion = '7.0'
    PowerShellHostVersion = '5.1'
    RequiredModules = @('ELECTRO.Core')
    FunctionsToExport = @('Start-Compressing', 'Switch-AudioTracks', 'Switch-AudioTracks-Batch', 'Start-MediaManagement', 'Start-YTDLP-Video', 'Start-YTDLP-Audio', 'Start-YTDLP-Subtitles', 'Start-YTDLP-Playlist')
    CmdletsToExport = @()
    VariablesToExport = @()
    AliasesToExport = @()
}
