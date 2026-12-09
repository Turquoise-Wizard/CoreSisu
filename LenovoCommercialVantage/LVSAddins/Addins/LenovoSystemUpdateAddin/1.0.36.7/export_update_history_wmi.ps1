########################################################################### 
#    Version 1.0 - 07/16/2018
#    Version 1.1 - 07/20/2018
#
#    ti_update_status.ps1: 
#
#    This script is designed to parse the most recent ThinInstaller log 
#    file and populate the Lenovo_Updates WMI class with status of updates
#    processed by ThinInstaller.  This class can then be inventoried by 
#    SCCM. 
#
#    Copyright Lenovo. All Rights Reserved.
########################################################################### 

###########################################################################
#    Functions
###########################################################################

#####################################
# Function to create class.
#####################################
function createclass {
    #make sure the Lenovo namespace exists
    $ns = [wmiclass]'root:__namespace'
    $sc = $ns.CreateInstance()
    $sc.Name = 'Lenovo'
    $sc.Put()

    #create Lenovo_Updates class insance in the Lenovo namespace 
    $myclass = New-Object System.Management.ManagementClass ("root\Lenovo", [string]::Empty, $null)
    $myclass["__CLASS"] = "Lenovo_Updates"
    $myclass.Qualifiers.Add("SMS_Report", $true)
    $myclass.Qualifiers.Add("SMS_Group_Name", "Lenovo_Updates")
    $myclass.Qualifiers.Add("SMS_Class_Id", "Lenovo_Updates")

    $myclass.Properties.Add("PackageID", [System.Management.CimType]::String, $false)
    $myclass.Properties.Add("Title", [System.Management.CimType]::String, $false)
    $myclass.Properties.Add("Status", [System.Management.CimType]::String, $false)
    $myclass.Properties.Add("AdditionalInfo", [System.Management.CimType]::String, $false)
	$myclass.Properties.Add("Version", [System.Management.CimType]::String, $false)
    $myclass.Properties.Add("Severity", [System.Management.CimType]::String, $false)
    $myclass.Properties.Add("InstallDate", [System.Management.CimType]::String, $false)
    
    $myclass.Properties["PackageID"].Qualifiers.Add("Key", $true)
    $myclass.Properties["PackageID"].Qualifiers.Add("SMS_Report", $true)
    $myclass.Properties["Title"].Qualifiers.Add("SMS_Report", $true)
    $myclass.Properties["Status"].Qualifiers.Add("SMS_Report", $true)
    $myclass.Properties["AdditionalInfo"].Qualifiers.Add("SMS_Report", $true)
	$myclass.Properties["Version"].Qualifiers.Add("SMS_Report", $true)
	$myclass.Properties["Severity"].Qualifiers.Add("SMS_Report", $true)
    $myclass.Properties["InstallDate"].Qualifiers.Add("SMS_Report", $true)


    $myclass.Put()
}

#####################################
# Function to add all update statuses 
# from log file to the WMI class
#####################################
function addstatus {
    # get current log file and parse

    # following path will need to be modified before implementing in production
    $updateHistory = "update_history.txt"

    Get-Content $updateHistory | ForEach-Object {
        $oneRecord = $_ -split " %-% "
        $packageid = $oneRecord[0]
        $title = $oneRecord[1]
        $status = $oneRecord[2]
        $additionalInfo = $oneRecord[3]
        $version = $oneRecord[4]
        $Severity = $oneRecord[5]
        $InstallDate = formatDate($oneRecord[6])
        try {
            $update = Get-WmiObject -Namespace root\Lenovo -Class Lenovo_Updates -Filter "PackageID = '$packageid'"
            if ($update.PackageID -eq $packageid) {
                if ($update.Status -ne $status -or $update.Title -ne $title -or $update.AdditionalInfo -ne $additionalInfo -or $update.Version -ne $version -or $update.Severity -ne $Severity -or $update.InstallDate -ne $InstallDate) {
                    $update.Status = $status
                    $update.Title = $title
                    $update.AdditionalInfo = $additionalInfo
                    $update.Version = $version
                    $update.Severity = $Severity
                    $update.InstallDate = $InstallDate
                    $update.Put()
                }
            }
            else {
                Set-WmiInstance -Namespace root\Lenovo -Class Lenovo_updates -Arguments @{PackageID = $packageid; Title = $title; Status = $status; AdditionalInfo = $additionalInfo; Version = $version; Severity = $Severity; InstallDate = $InstallDate} -PutType CreateOnly
            }
        }
        catch {
            "Did not add"
            $packageid + " " + $title + " " + $status
        }
    }

}

function formatDate ($date) {
    if($date -imatch ""){
        try{
            $dateLong = [long]$date
            if($dateLong -gt 0){
                $dateString = Get-Date -Date $dateLong -Format (Get-Culture).DateTimeFormat.ShortDatePattern
                $timeString = Get-Date -Date $dateLong -Format (Get-Culture).DateTimeFormat.ShortTimePattern
                return $dateString + ' ' + $timeString
            }
        }catch{}
    }
    return ""
}

function addOldData ($oldData) {
    if($oldData) {
        foreach($item in $oldData) {
            $packageid = $item.PackageID
            $title = $item.Title
            $status = $item.Status
            $additionalInfo = $item.AdditionalInfo
            $version = $item.Version
            $Severity = $item.Severity
            try {
                Set-WmiInstance -Namespace root\Lenovo -Class Lenovo_updates -Arguments @{PackageID = $packageid; Title = $title; Status = $status; AdditionalInfo = $additionalInfo; Version = $version; Severity = $Severity; InstallDate = ''} -PutType CreateOnly
            }
            catch {
                "Did not add"
                $packageid + " " + $title + " " + $status
            }
        }      
    }
}

function HasInstallDateProperty {
    $obj = Get-WmiObject -Namespace root\Lenovo -Class Lenovo_Updates -List
    if($obj -eq $null)
    {
        return $true
    }
	else
	{
		foreach($property in $obj.Properties) 
		{ 
			if ( $property.Name -eq 'InstallDate') 
			{ 
				return $true 
			} 
		} 
	}
    return $false
}


###########################################################################
#    Main
###########################################################################

# Create custom class if needed
[void](Get-WMIObject -Namespace root\Lenovo Lenovo_Updates -ErrorAction SilentlyContinue -ErrorVariable wmiclasserror)
if ($wmiclasserror) {
    try { 
        createclass 
    }
    catch {
        "Could not create WMI class"
        Exit 1
    }
}

$isSeverityExists = $false
$isSeverityExists = HasInstallDateProperty

if($isSeverityExists -ne $true) {
    $OldData = Get-WmiObject -Namespace root\Lenovo -Class Lenovo_Updates -ErrorAction SilentlyContinue | Select-Object -Property PackageID,Title,Status,AdditionalInfo,Version,Severity
    Remove-WmiObject -Namespace root\Lenovo -Class Lenovo_Updates -ErrorAction SilentlyContinue
    try { 
        createclass 
    }
    catch {
        "Could not create WMI class"
        Exit 1
    }
    addOldData $oldData
}

addstatus

# Optional to execute a H/W inventory cycle - requires CM Client installed
#$SMSCli = [wmiclass] "\\.\root\ccm:SMS_Client"
#$SMSCli.TriggerSchedule("{00000000-0000-0000-0000-000000000001}")

# SIG # Begin signature block
# MIIt7QYJKoZIhvcNAQcCoIIt3jCCLdoCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCAChqTKfa4doIM7
# MUPwQd8DvV5gPtljPV+yIgcRxXl4FqCCJuowggWNMIIEdaADAgECAhAOmxiO+dAt
# 5+/bUOIIQBhaMA0GCSqGSIb3DQEBDAUAMGUxCzAJBgNVBAYTAlVTMRUwEwYDVQQK
# EwxEaWdpQ2VydCBJbmMxGTAXBgNVBAsTEHd3dy5kaWdpY2VydC5jb20xJDAiBgNV
# BAMTG0RpZ2lDZXJ0IEFzc3VyZWQgSUQgUm9vdCBDQTAeFw0yMjA4MDEwMDAwMDBa
# Fw0zMTExMDkyMzU5NTlaMGIxCzAJBgNVBAYTAlVTMRUwEwYDVQQKEwxEaWdpQ2Vy
# dCBJbmMxGTAXBgNVBAsTEHd3dy5kaWdpY2VydC5jb20xITAfBgNVBAMTGERpZ2lD
# ZXJ0IFRydXN0ZWQgUm9vdCBHNDCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoC
# ggIBAL/mkHNo3rvkXUo8MCIwaTPswqclLskhPfKK2FnC4SmnPVirdprNrnsbhA3E
# MB/zG6Q4FutWxpdtHauyefLKEdLkX9YFPFIPUh/GnhWlfr6fqVcWWVVyr2iTcMKy
# unWZanMylNEQRBAu34LzB4TmdDttceItDBvuINXJIB1jKS3O7F5OyJP4IWGbNOsF
# xl7sWxq868nPzaw0QF+xembud8hIqGZXV59UWI4MK7dPpzDZVu7Ke13jrclPXuU1
# 5zHL2pNe3I6PgNq2kZhAkHnDeMe2scS1ahg4AxCN2NQ3pC4FfYj1gj4QkXCrVYJB
# MtfbBHMqbpEBfCFM1LyuGwN1XXhm2ToxRJozQL8I11pJpMLmqaBn3aQnvKFPObUR
# WBf3JFxGj2T3wWmIdph2PVldQnaHiZdpekjw4KISG2aadMreSx7nDmOu5tTvkpI6
# nj3cAORFJYm2mkQZK37AlLTSYW3rM9nF30sEAMx9HJXDj/chsrIRt7t/8tWMcCxB
# YKqxYxhElRp2Yn72gLD76GSmM9GJB+G9t+ZDpBi4pncB4Q+UDCEdslQpJYls5Q5S
# UUd0viastkF13nqsX40/ybzTQRESW+UQUOsxxcpyFiIJ33xMdT9j7CFfxCBRa2+x
# q4aLT8LWRV+dIPyhHsXAj6KxfgommfXkaS+YHS312amyHeUbAgMBAAGjggE6MIIB
# NjAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQWBBTs1+OC0nFdZEzfLmc/57qYrhwP
# TzAfBgNVHSMEGDAWgBRF66Kv9JLLgjEtUYunpyGd823IDzAOBgNVHQ8BAf8EBAMC
# AYYweQYIKwYBBQUHAQEEbTBrMCQGCCsGAQUFBzABhhhodHRwOi8vb2NzcC5kaWdp
# Y2VydC5jb20wQwYIKwYBBQUHMAKGN2h0dHA6Ly9jYWNlcnRzLmRpZ2ljZXJ0LmNv
# bS9EaWdpQ2VydEFzc3VyZWRJRFJvb3RDQS5jcnQwRQYDVR0fBD4wPDA6oDigNoY0
# aHR0cDovL2NybDMuZGlnaWNlcnQuY29tL0RpZ2lDZXJ0QXNzdXJlZElEUm9vdENB
# LmNybDARBgNVHSAECjAIMAYGBFUdIAAwDQYJKoZIhvcNAQEMBQADggEBAHCgv0Nc
# Vec4X6CjdBs9thbX979XB72arKGHLOyFXqkauyL4hxppVCLtpIh3bb0aFPQTSnov
# Lbc47/T/gLn4offyct4kvFIDyE7QKt76LVbP+fT3rDB6mouyXtTP0UNEm0Mh65Zy
# oUi0mcudT6cGAxN3J0TU53/oWajwvy8LpunyNDzs9wPHh6jSTEAZNUZqaVSwuKFW
# juyk1T3osdz9HNj0d1pcVIxv76FQPfx2CWiEn2/K2yCNNWAcAgPLILCsWKAOQGPF
# mCLBsln1VWvPJ6tsds5vIy30fnFqI2si/xK4VC0nftg62fC2h5b9W9FcrBjDTZ9z
# twGpn1eqXijiuZQwggWQMIIDeKADAgECAhAFmxtXno4hMuI5B72nd3VcMA0GCSqG
# SIb3DQEBDAUAMGIxCzAJBgNVBAYTAlVTMRUwEwYDVQQKEwxEaWdpQ2VydCBJbmMx
# GTAXBgNVBAsTEHd3dy5kaWdpY2VydC5jb20xITAfBgNVBAMTGERpZ2lDZXJ0IFRy
# dXN0ZWQgUm9vdCBHNDAeFw0xMzA4MDExMjAwMDBaFw0zODAxMTUxMjAwMDBaMGIx
# CzAJBgNVBAYTAlVTMRUwEwYDVQQKEwxEaWdpQ2VydCBJbmMxGTAXBgNVBAsTEHd3
# dy5kaWdpY2VydC5jb20xITAfBgNVBAMTGERpZ2lDZXJ0IFRydXN0ZWQgUm9vdCBH
# NDCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIBAL/mkHNo3rvkXUo8MCIw
# aTPswqclLskhPfKK2FnC4SmnPVirdprNrnsbhA3EMB/zG6Q4FutWxpdtHauyefLK
# EdLkX9YFPFIPUh/GnhWlfr6fqVcWWVVyr2iTcMKyunWZanMylNEQRBAu34LzB4Tm
# dDttceItDBvuINXJIB1jKS3O7F5OyJP4IWGbNOsFxl7sWxq868nPzaw0QF+xembu
# d8hIqGZXV59UWI4MK7dPpzDZVu7Ke13jrclPXuU15zHL2pNe3I6PgNq2kZhAkHnD
# eMe2scS1ahg4AxCN2NQ3pC4FfYj1gj4QkXCrVYJBMtfbBHMqbpEBfCFM1LyuGwN1
# XXhm2ToxRJozQL8I11pJpMLmqaBn3aQnvKFPObURWBf3JFxGj2T3wWmIdph2PVld
# QnaHiZdpekjw4KISG2aadMreSx7nDmOu5tTvkpI6nj3cAORFJYm2mkQZK37AlLTS
# YW3rM9nF30sEAMx9HJXDj/chsrIRt7t/8tWMcCxBYKqxYxhElRp2Yn72gLD76GSm
# M9GJB+G9t+ZDpBi4pncB4Q+UDCEdslQpJYls5Q5SUUd0viastkF13nqsX40/ybzT
# QRESW+UQUOsxxcpyFiIJ33xMdT9j7CFfxCBRa2+xq4aLT8LWRV+dIPyhHsXAj6Kx
# fgommfXkaS+YHS312amyHeUbAgMBAAGjQjBAMA8GA1UdEwEB/wQFMAMBAf8wDgYD
# VR0PAQH/BAQDAgGGMB0GA1UdDgQWBBTs1+OC0nFdZEzfLmc/57qYrhwPTzANBgkq
# hkiG9w0BAQwFAAOCAgEAu2HZfalsvhfEkRvDoaIAjeNkaA9Wz3eucPn9mkqZucl4
# XAwMX+TmFClWCzZJXURj4K2clhhmGyMNPXnpbWvWVPjSPMFDQK4dUPVS/JA7u5iZ
# aWvHwaeoaKQn3J35J64whbn2Z006Po9ZOSJTROvIXQPK7VB6fWIhCoDIc2bRoAVg
# X+iltKevqPdtNZx8WorWojiZ83iL9E3SIAveBO6Mm0eBcg3AFDLvMFkuruBx8lbk
# apdvklBtlo1oepqyNhR6BvIkuQkRUNcIsbiJeoQjYUIp5aPNoiBB19GcZNnqJqGL
# FNdMGbJQQXE9P01wI4YMStyB0swylIQNCAmXHE/A7msgdDDS4Dk0EIUhFQEI6FUy
# 3nFJ2SgXUE3mvk3RdazQyvtBuEOlqtPDBURPLDab4vriRbgjU2wGb2dVf0a1TD9u
# KFp5JtKkqGKX0h7i7UqLvBv9R0oN32dmfrJbQdA75PQ79ARj6e/CVABRoIoqyc54
# zNXqhwQYs86vSYiv85KZtrPmYQ/ShQDnUBrkG5WdGaG5nLGbsQAe79APT0JsyQq8
# 7kP6OnGlyE0mpTX9iV28hWIdMtKgK1TtmlfB2/oQzxm3i0objwG2J5VT6LaJbVu8
# aNQj6ItRolb58KaAoNYes7wPD1N1KarqE3fk3oyBIa0HEEcRrYc9B9F1vM/zZn4w
# ggawMIIEmKADAgECAhAIrUCyYNKcTJ9ezam9k67ZMA0GCSqGSIb3DQEBDAUAMGIx
# CzAJBgNVBAYTAlVTMRUwEwYDVQQKEwxEaWdpQ2VydCBJbmMxGTAXBgNVBAsTEHd3
# dy5kaWdpY2VydC5jb20xITAfBgNVBAMTGERpZ2lDZXJ0IFRydXN0ZWQgUm9vdCBH
# NDAeFw0yMTA0MjkwMDAwMDBaFw0zNjA0MjgyMzU5NTlaMGkxCzAJBgNVBAYTAlVT
# MRcwFQYDVQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1
# c3RlZCBHNCBDb2RlIFNpZ25pbmcgUlNBNDA5NiBTSEEzODQgMjAyMSBDQTEwggIi
# MA0GCSqGSIb3DQEBAQUAA4ICDwAwggIKAoICAQDVtC9C0CiteLdd1TlZG7GIQvUz
# jOs9gZdwxbvEhSYwn6SOaNhc9es0JAfhS0/TeEP0F9ce2vnS1WcaUk8OoVf8iJnB
# kcyBAz5NcCRks43iCH00fUyAVxJrQ5qZ8sU7H/Lvy0daE6ZMswEgJfMQ04uy+wjw
# iuCdCcBlp/qYgEk1hz1RGeiQIXhFLqGfLOEYwhrMxe6TSXBCMo/7xuoc82VokaJN
# TIIRSFJo3hC9FFdd6BgTZcV/sk+FLEikVoQ11vkunKoAFdE3/hoGlMJ8yOobMubK
# wvSnowMOdKWvObarYBLj6Na59zHh3K3kGKDYwSNHR7OhD26jq22YBoMbt2pnLdK9
# RBqSEIGPsDsJ18ebMlrC/2pgVItJwZPt4bRc4G/rJvmM1bL5OBDm6s6R9b7T+2+T
# YTRcvJNFKIM2KmYoX7BzzosmJQayg9Rc9hUZTO1i4F4z8ujo7AqnsAMrkbI2eb73
# rQgedaZlzLvjSFDzd5Ea/ttQokbIYViY9XwCFjyDKK05huzUtw1T0PhH5nUwjeww
# k3YUpltLXXRhTT8SkXbev1jLchApQfDVxW0mdmgRQRNYmtwmKwH0iU1Z23jPgUo+
# QEdfyYFQc4UQIyFZYIpkVMHMIRroOBl8ZhzNeDhFMJlP/2NPTLuqDQhTQXxYPUez
# +rbsjDIJAsxsPAxWEQIDAQABo4IBWTCCAVUwEgYDVR0TAQH/BAgwBgEB/wIBADAd
# BgNVHQ4EFgQUaDfg67Y7+F8Rhvv+YXsIiGX0TkIwHwYDVR0jBBgwFoAU7NfjgtJx
# XWRM3y5nP+e6mK4cD08wDgYDVR0PAQH/BAQDAgGGMBMGA1UdJQQMMAoGCCsGAQUF
# BwMDMHcGCCsGAQUFBwEBBGswaTAkBggrBgEFBQcwAYYYaHR0cDovL29jc3AuZGln
# aWNlcnQuY29tMEEGCCsGAQUFBzAChjVodHRwOi8vY2FjZXJ0cy5kaWdpY2VydC5j
# b20vRGlnaUNlcnRUcnVzdGVkUm9vdEc0LmNydDBDBgNVHR8EPDA6MDigNqA0hjJo
# dHRwOi8vY3JsMy5kaWdpY2VydC5jb20vRGlnaUNlcnRUcnVzdGVkUm9vdEc0LmNy
# bDAcBgNVHSAEFTATMAcGBWeBDAEDMAgGBmeBDAEEATANBgkqhkiG9w0BAQwFAAOC
# AgEAOiNEPY0Idu6PvDqZ01bgAhql+Eg08yy25nRm95RysQDKr2wwJxMSnpBEn0v9
# nqN8JtU3vDpdSG2V1T9J9Ce7FoFFUP2cvbaF4HZ+N3HLIvdaqpDP9ZNq4+sg0dVQ
# eYiaiorBtr2hSBh+3NiAGhEZGM1hmYFW9snjdufE5BtfQ/g+lP92OT2e1JnPSt0o
# 618moZVYSNUa/tcnP/2Q0XaG3RywYFzzDaju4ImhvTnhOE7abrs2nfvlIVNaw8rp
# avGiPttDuDPITzgUkpn13c5UbdldAhQfQDN8A+KVssIhdXNSy0bYxDQcoqVLjc1v
# djcshT8azibpGL6QB7BDf5WIIIJw8MzK7/0pNVwfiThV9zeKiwmhywvpMRr/Lhlc
# OXHhvpynCgbWJme3kuZOX956rEnPLqR0kq3bPKSchh/jwVYbKyP/j7XqiHtwa+ag
# uv06P0WmxOgWkVKLQcBIhEuWTatEQOON8BUozu3xGFYHKi8QxAwIZDwzj64ojDzL
# j4gLDb879M4ee47vtevLt/B3E+bnKD+sEq6lLyJsQfmCXBVmzGwOysWGw/YmMwwH
# S6DTBwJqakAwSEs0qFEgu60bhQjiWQ1tygVQK+pKHJ6l/aCnHwZ05/LWUpD9r4VI
# IflXO7ScA+2GRfS0YW6/aOImYIbqyK+p/pQd52MbOoZWeE4wgga0MIIEnKADAgEC
# AhANx6xXBf8hmS5AQyIMOkmGMA0GCSqGSIb3DQEBCwUAMGIxCzAJBgNVBAYTAlVT
# MRUwEwYDVQQKEwxEaWdpQ2VydCBJbmMxGTAXBgNVBAsTEHd3dy5kaWdpY2VydC5j
# b20xITAfBgNVBAMTGERpZ2lDZXJ0IFRydXN0ZWQgUm9vdCBHNDAeFw0yNTA1MDcw
# MDAwMDBaFw0zODAxMTQyMzU5NTlaMGkxCzAJBgNVBAYTAlVTMRcwFQYDVQQKEw5E
# aWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNlcnQgVHJ1c3RlZCBHNCBUaW1l
# U3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBDQTEwggIiMA0GCSqGSIb3DQEB
# AQUAA4ICDwAwggIKAoICAQC0eDHTCphBcr48RsAcrHXbo0ZodLRRF51NrY0NlLWZ
# loMsVO1DahGPNRcybEKq+RuwOnPhof6pvF4uGjwjqNjfEvUi6wuim5bap+0lgloM
# 2zX4kftn5B1IpYzTqpyFQ/4Bt0mAxAHeHYNnQxqXmRinvuNgxVBdJkf77S2uPoCj
# 7GH8BLuxBG5AvftBdsOECS1UkxBvMgEdgkFiDNYiOTx4OtiFcMSkqTtF2hfQz3zQ
# Sku2Ws3IfDReb6e3mmdglTcaarps0wjUjsZvkgFkriK9tUKJm/s80FiocSk1VYLZ
# lDwFt+cVFBURJg6zMUjZa/zbCclF83bRVFLeGkuAhHiGPMvSGmhgaTzVyhYn4p0+
# 8y9oHRaQT/aofEnS5xLrfxnGpTXiUOeSLsJygoLPp66bkDX1ZlAeSpQl92QOMeRx
# ykvq6gbylsXQskBBBnGy3tW/AMOMCZIVNSaz7BX8VtYGqLt9MmeOreGPRdtBx3yG
# OP+rx3rKWDEJlIqLXvJWnY0v5ydPpOjL6s36czwzsucuoKs7Yk/ehb//Wx+5kMqI
# MRvUBDx6z1ev+7psNOdgJMoiwOrUG2ZdSoQbU2rMkpLiQ6bGRinZbI4OLu9BMIFm
# 1UUl9VnePs6BaaeEWvjJSjNm2qA+sdFUeEY0qVjPKOWug/G6X5uAiynM7Bu2ayBj
# UwIDAQABo4IBXTCCAVkwEgYDVR0TAQH/BAgwBgEB/wIBADAdBgNVHQ4EFgQU729T
# SunkBnx6yuKQVvYv1Ensy04wHwYDVR0jBBgwFoAU7NfjgtJxXWRM3y5nP+e6mK4c
# D08wDgYDVR0PAQH/BAQDAgGGMBMGA1UdJQQMMAoGCCsGAQUFBwMIMHcGCCsGAQUF
# BwEBBGswaTAkBggrBgEFBQcwAYYYaHR0cDovL29jc3AuZGlnaWNlcnQuY29tMEEG
# CCsGAQUFBzAChjVodHRwOi8vY2FjZXJ0cy5kaWdpY2VydC5jb20vRGlnaUNlcnRU
# cnVzdGVkUm9vdEc0LmNydDBDBgNVHR8EPDA6MDigNqA0hjJodHRwOi8vY3JsMy5k
# aWdpY2VydC5jb20vRGlnaUNlcnRUcnVzdGVkUm9vdEc0LmNybDAgBgNVHSAEGTAX
# MAgGBmeBDAEEAjALBglghkgBhv1sBwEwDQYJKoZIhvcNAQELBQADggIBABfO+xaA
# HP4HPRF2cTC9vgvItTSmf83Qh8WIGjB/T8ObXAZz8OjuhUxjaaFdleMM0lBryPTQ
# M2qEJPe36zwbSI/mS83afsl3YTj+IQhQE7jU/kXjjytJgnn0hvrV6hqWGd3rLAUt
# 6vJy9lMDPjTLxLgXf9r5nWMQwr8Myb9rEVKChHyfpzee5kH0F8HABBgr0UdqirZ7
# bowe9Vj2AIMD8liyrukZ2iA/wdG2th9y1IsA0QF8dTXqvcnTmpfeQh35k5zOCPmS
# Nq1UH410ANVko43+Cdmu4y81hjajV/gxdEkMx1NKU4uHQcKfZxAvBAKqMVuqte69
# M9J6A47OvgRaPs+2ykgcGV00TYr2Lr3ty9qIijanrUR3anzEwlvzZiiyfTPjLbnF
# RsjsYg39OlV8cipDoq7+qNNjqFzeGxcytL5TTLL4ZaoBdqbhOhZ3ZRDUphPvSRmM
# Thi0vw9vODRzW6AxnJll38F0cuJG7uEBYTptMSbhdhGQDpOXgpIUsWTjd6xpR6oa
# Qf/DJbg3s6KCLPAlZ66RzIg9sC+NJpud/v4+7RWsWCiKi9EOLLHfMR2ZyJ/+xhCx
# 9yHbxtl5TPau1j/1MIDpMPx0LckTetiSuEtQvLsNz3Qbp7wGWqbIiOWCnb5WqxL3
# /BAPvIXKUjPSxyZsq8WhbaM2tszWkPZPubdcMIIG7TCCBNWgAwIBAgIQCE/cM09+
# RU7bww+P+ZIYNTANBgkqhkiG9w0BAQsFADBpMQswCQYDVQQGEwJVUzEXMBUGA1UE
# ChMORGlnaUNlcnQsIEluYy4xQTA/BgNVBAMTOERpZ2lDZXJ0IFRydXN0ZWQgRzQg
# VGltZVN0YW1waW5nIFJTQTQwOTYgU0hBMjU2IDIwMjUgQ0ExMB4XDTI2MDgwNTAw
# MDAwMFoXDTM3MTEwNDIzNTk1OVowYzELMAkGA1UEBhMCVVMxFzAVBgNVBAoTDkRp
# Z2lDZXJ0LCBJbmMuMTswOQYDVQQDEzJEaWdpQ2VydCBTSEEyNTYgUlNBNDA5NiBU
# aW1lc3RhbXAgUmVzcG9uZGVyIDIwMjYgMTCCAiIwDQYJKoZIhvcNAQEBBQADggIP
# ADCCAgoCggIBALZ7pvLJ/s1K+NSbTGWz/TjGMPh8CQ6RucZCLv5anHzWJjF/NWJr
# FIhy24fcpKXlgRiky4WAawDfU3YP0BMxt9l3Dm5oCG5Z69AqEN1kgHg2epx+l+lZ
# BcmJCcN0ASURML5uFIS80sZsDwO3BSkUxDjLJhBI+qiZP3aixAC/qEGLjsBNlLol
# 9VZ7pfGEXiMlneJIC5/YKuizVzNFKZZEeoy/0B8Zm+nzKBgSWG52lCO1w+nCg6Xp
# CtklTJXeIg283hw7TmmsZXR+SMbjbrEOvZ3fP2VxIgeR28Y90ZStd3F9VuA5RVyn
# b/whITPAo9b75Zr4Ta6Mj3URm26QZYMn/FnbuTegcoRcFEZ9FOqM5T6MTdtr/n74
# lIT/ug0eeOzmZ6QTFg33otX+bFRsIolvykE1jive4PuESaT8zzVeFWDAMDtozNgL
# ctkGD1ZjkEyZtJrLl5ya0m5doH/ScpaZCZVl6pNUOCybMc/kxC6EAmSJY24L0yYK
# D1Nkddsnb/ItVKi/2nXpQNMu1PT5prW83vV8d67WowuUs0HdY4H8AMLGvdL/WHEj
# 3ZnqMqAQQP9u3Ai9t+5eQ02GDwy0ODjdzi0xlp70W+ow63/0++YDEX1M0iwgUHwb
# rJvfpklkZQvw3+kv3vUPItdwroczk9icflf55W1zOEKAcJVAIXpcMCU9AgMBAAGj
# ggGVMIIBkTAMBgNVHRMBAf8EAjAAMB0GA1UdDgQWBBQUyWOKMC7USvtulPPm40B+
# 9ezN4jAfBgNVHSMEGDAWgBTvb1NK6eQGfHrK4pBW9i/USezLTjAOBgNVHQ8BAf8E
# BAMCB4AwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwgwgZUGCCsGAQUFBwEBBIGIMIGF
# MCQGCCsGAQUFBzABhhhodHRwOi8vb2NzcC5kaWdpY2VydC5jb20wXQYIKwYBBQUH
# MAKGUWh0dHA6Ly9jYWNlcnRzLmRpZ2ljZXJ0LmNvbS9EaWdpQ2VydFRydXN0ZWRH
# NFRpbWVTdGFtcGluZ1JTQTQwOTZTSEEyNTYyMDI1Q0ExLmNydDBfBgNVHR8EWDBW
# MFSgUqBQhk5odHRwOi8vY3JsMy5kaWdpY2VydC5jb20vRGlnaUNlcnRUcnVzdGVk
# RzRUaW1lU3RhbXBpbmdSU0E0MDk2U0hBMjU2MjAyNUNBMS5jcmwwIAYDVR0gBBkw
# FzAIBgZngQwBBAIwCwYJYIZIAYb9bAcBMA0GCSqGSIb3DQEBCwUAA4ICAQCNxTph
# Hp1SCt+ZrAmAfn0oQLFr0mLywSLaDXQIENoyKqxrFbJblzCVP/pkXmwXOdrOpWyg
# LzlT12os5ipDCy35RBCg2UMeApEtrfGhz45F4Wt4WGdNdIbRWt3YTYJmpR+b7lr4
# d7Uwn+H600u4D7RnOGf8Wj4UNgAdZkfHhHv1mx9EVh71SJelcEN/oORSjXzdjfw1
# iZH9d8Nh/thn6hH23d+VsPAr6GAYyzSA02nXD1nYLI7Ijmiv+xLCiYC41DSFYL3G
# hTiy0PxpawPtGRyaBVGzq+UiTfM8pD7KVyF5aQyWP4KhVGUUTnmm/RlYJoW3TiXA
# /+t0YcT2oRVBm3JETjajHug2AL+v5jhtKVnd3D0rbHXEu27o+Q8p4sEWPMqKDB+q
# bceb6T/6WcwTwXmQ9lOCLLYcsQeSWmvKqzpAec9etE14jOQAzLKWdE3w/TCaKtLR
# aRT7LCkRYVnhA2D73FLje1O5b3HR5eHs0NzU/+xX7NbEdcofy0W3Wdwd1XOqtlpg
# /JgwtKfZM5dqO94lbUveOiJBI+xZEbGRsMNbXmMREUTgu+Oca7Y73MPWcslIx2Vh
# kSKSXjDbD6rgg39H5Mh7QfieAIjWagkJNt68Yfim6cjEzVSiLSeZfdkr5dtFPTW6
# jATlWJdYeeDRGCyatf8R1hSjzSvdN8yWQPT9gzCCB2QwggVMoAMCAQICEAe00MpM
# sXcjrBCNFx0EIAUwDQYJKoZIhvcNAQELBQAwaTELMAkGA1UEBhMCVVMxFzAVBgNV
# BAoTDkRpZ2lDZXJ0LCBJbmMuMUEwPwYDVQQDEzhEaWdpQ2VydCBUcnVzdGVkIEc0
# IENvZGUgU2lnbmluZyBSU0E0MDk2IFNIQTM4NCAyMDIxIENBMTAeFw0yNjAxMzEw
# MDAwMDBaFw0yNzAyMTAyMzU5NTlaMGwxCzAJBgNVBAYTAlVTMRcwFQYDVQQIEw5O
# b3J0aCBDYXJvbGluYTEUMBIGA1UEBxMLTW9ycmlzdmlsbGUxDzANBgNVBAoTBkxl
# bm92bzEMMAoGA1UECxMDRzE3MQ8wDQYDVQQDEwZMZW5vdm8wggIiMA0GCSqGSIb3
# DQEBAQUAA4ICDwAwggIKAoICAQCJ/2wEEjI2Fith3vWY9xlzKNcMQm2Rhc+o8R/n
# 4aYVN4esXj1Fq+n+HX6YHPuD8N8cDNxwgCqWYSplQji41PYoYLypV+AtahYvzyD3
# 3Z6Qv4cRXDIwZKbzbOglkE4CT0PolwzEvvuOsubro9oPKZVBZny46CVdq9wyplH0
# KDvbhBHqfT4OPqDo7cCduBoSHHfe1fInaETldz8KF3fN4yt97OS1lm+2b7sIDEOx
# SwNpBvARtUY2B/Hw0v7uYTm32psDPhT/ViLnyDz+//ltD/5TMBk5hG93r/tA4fN7
# WxmjXozLge37OcEkIQVecSUFU74Ds+zx7MySAXOzS2cScfVsjI6dsEXr3Y2TsrbU
# 6MNJ73bEnnTnrlC80zm4f28ztOaB+utZcUkP1WW85eXwDPosH5McIGJ/PFS646Ux
# jM736p8CxQ2ugxwqlJTsDOFnoww2gOEsGCqghaiZwhcjbmS1kP36ezL4buYPtySd
# ViBjrkhcHgeuQimSb27gAf8Po/syqzZHhk2Yu8433CxH8syVXasB3g5XYUrzgVfo
# MwXs8TU27hjZTSlW5qLhycNQ2bIzGZOGSXdJtx9waqJOShlRQdAnnjpUo3c/VQYH
# AMgtDGZws39S3w9WpaRrt7aKeAnb3lToRBOPDJgaE9IwsDoKt7u8zMB5lulJIymW
# hoECBwIDAQABo4ICAzCCAf8wHwYDVR0jBBgwFoAUaDfg67Y7+F8Rhvv+YXsIiGX0
# TkIwHQYDVR0OBBYEFNXNbjmeamzHeoCP13Pmbf7yfwReMD4GA1UdIAQ3MDUwMwYG
# Z4EMAQQBMCkwJwYIKwYBBQUHAgEWG2h0dHA6Ly93d3cuZGlnaWNlcnQuY29tL0NQ
# UzAOBgNVHQ8BAf8EBAMCB4AwEwYDVR0lBAwwCgYIKwYBBQUHAwMwgbUGA1UdHwSB
# rTCBqjBToFGgT4ZNaHR0cDovL2NybDMuZGlnaWNlcnQuY29tL0RpZ2lDZXJ0VHJ1
# c3RlZEc0Q29kZVNpZ25pbmdSU0E0MDk2U0hBMzg0MjAyMUNBMS5jcmwwU6BRoE+G
# TWh0dHA6Ly9jcmw0LmRpZ2ljZXJ0LmNvbS9EaWdpQ2VydFRydXN0ZWRHNENvZGVT
# aWduaW5nUlNBNDA5NlNIQTM4NDIwMjFDQTEuY3JsMIGUBggrBgEFBQcBAQSBhzCB
# hDAkBggrBgEFBQcwAYYYaHR0cDovL29jc3AuZGlnaWNlcnQuY29tMFwGCCsGAQUF
# BzAChlBodHRwOi8vY2FjZXJ0cy5kaWdpY2VydC5jb20vRGlnaUNlcnRUcnVzdGVk
# RzRDb2RlU2lnbmluZ1JTQTQwOTZTSEEzODQyMDIxQ0ExLmNydDAJBgNVHRMEAjAA
# MA0GCSqGSIb3DQEBCwUAA4ICAQCnDvhl4DI+hoDXp//c+h2N6NMKLg1c2AtL8ZqM
# koxU3hdY7V52JKW5AYbZrMtt8SmcrOz/IsHDMx1F9DxNEoMYdt42WZJR97QS+PGc
# l0SvTuqa70Ll42b2AuTVaU+HF/Y4TE3bViowjt2gDHdKp8V8SCGGqPKslnYZ3eg6
# Ge4ma4+nLoD9mWyvrLVfP9WKaVDOo5pvQgoAAdBp6UhATb+slLSSvpr10yW0fWFD
# RTIkl6hRqNVmXyQSpt2etK0Djp+P7Tdb5KuovFeO3IoncYloe3/56q5910J6+RzR
# PjubyWYBrTnaFJ04uQlijbg+5IqEw5A/6SzNKQK9Tpm/2m9HDah/whuBHJhWgSii
# ZQi+rWAbbQ6G8Y3W2cifGLUPoG/QveZNKVgUAkcF+ZjBmLvSPUrx+VnO3SDz6EqR
# yS3EA12wFcivK35DCW5KF4aojL08LVkVnuYo7JK84eb52MokL7Y/Np7Z1NF07NK6
# Xk8gwlMcUNR2D2CwGJw+PuQG50WXdnfI9sWAkOh6DF1A4Pu11WyamcOROGTS6Hy7
# BCerSVhkrVbEj6LfyHnXZOElxSAR53oWIMfKQuX6lqheOxbvCmyIabEvtDzf5s5D
# EA64D4MaWTewZ7LMwm1NwpXl3wKzE+9NFXRviAWF2jFHyqBr6VPjoSU+pOcKvzSe
# PjCzDzGCBlkwggZVAgEBMH0waTELMAkGA1UEBhMCVVMxFzAVBgNVBAoTDkRpZ2lD
# ZXJ0LCBJbmMuMUEwPwYDVQQDEzhEaWdpQ2VydCBUcnVzdGVkIEc0IENvZGUgU2ln
# bmluZyBSU0E0MDk2IFNIQTM4NCAyMDIxIENBMQIQB7TQykyxdyOsEI0XHQQgBTAN
# BglghkgBZQMEAgEFAKCBhDAYBgorBgEEAYI3AgEMMQowCKACgAChAoAAMBkGCSqG
# SIb3DQEJAzEMBgorBgEEAYI3AgEEMBwGCisGAQQBgjcCAQsxDjAMBgorBgEEAYI3
# AgEVMC8GCSqGSIb3DQEJBDEiBCBYVMHplmpwaAsdniMk6u94VAPgIhhrnOzjqYJg
# /pWAuTANBgkqhkiG9w0BAQEFAASCAgBr+fHXfu7uK/DoFOivhK4m4Gnfb5HcZ1zu
# hbC3/1EITWxoWApeqU2M/lbze1XVCsA3hD6HFqpX+0c/xbK/eeAsK69drdjijiNe
# 0kmYzq1hULAJ7h+fFoNSKVjOtQ9qZKo58aGFxmmnsWH9yEh/12wELFQGcRQn6DVK
# +5mFtqa1X7O3pdlu+QMl5eOYgK8sCPdKMEJW9B7BA53uEGu4/YGqJVHHJXXBJzUh
# xJsTVb+kb6Vih9igf7Cftm31Ngu4QXu4Aa0uDLyEAWFUsa3+tDhJ19/1aQ1Ibylv
# 2PYU/najlTjalh8OiKKtau3IzTlen0DWFKYj8urJX5U65D4HX1n6AFKbyBAcjZMJ
# XrOsb9tQOkaVCCuvLGsAd6eLH0HEhIxTqo6VT4YNCQPtbIb+56SFSbf48tO4lIMT
# Mjys2qsGKtg7i+qTMi+rZfQ4ExtJgEJxkg1AOvm7d59MT593QAF79kEl7cu0bXZj
# AIlnCIhsoC8CRKC6ZaVfAHEb+TBBxVpt8jHH659FlrIOeS9kJ1m2TsAo8nvI1aIz
# nsEevkuAxjZN1a8M2UTA0ZQlexsxV9ymb05p2diz86GGYbu8O+1n+Naj8TkZsJB2
# lH+fykotPlOSIQZFS4wpi6sZUT/xJPVa3Zc8H12FN7o4Lp3Rm56Kc37CN+nLEkwD
# R2SMofGA0qGCAyYwggMiBgkqhkiG9w0BCQYxggMTMIIDDwIBATB9MGkxCzAJBgNV
# BAYTAlVTMRcwFQYDVQQKEw5EaWdpQ2VydCwgSW5jLjFBMD8GA1UEAxM4RGlnaUNl
# cnQgVHJ1c3RlZCBHNCBUaW1lU3RhbXBpbmcgUlNBNDA5NiBTSEEyNTYgMjAyNSBD
# QTECEAhP3DNPfkVO28MPj/mSGDUwDQYJYIZIAWUDBAIBBQCgaTAYBgkqhkiG9w0B
# CQMxCwYJKoZIhvcNAQcBMBwGCSqGSIb3DQEJBTEPFw0yNjEwMTMwODUxMzBaMC8G
# CSqGSIb3DQEJBDEiBCBC9i94UbSu6k/kKIos6CY6iOeczAvrGJOSOBmxZwlHMjAN
# BgkqhkiG9w0BAQEFAASCAgCSGFKhet4HQnLkSi06rufqgJQniHoPSfdihRC68+GU
# gyrsdtuMibT2yB+q++7mPML3gmkKMV/jReQm0y5OTpaCE/RqZxluAjQGfh7Fo3cM
# IhamwjtzeMDsU9sE6bxGPE1ciUSEnXzKnGxiz8mW5fOa1rwatA6TpJuIRWOBJJLg
# oawaEO9PpWmaWSmFW8JIPn8RJghuUoem1Jgeu3k8f1mKBY/F5xAcLvLSBmlQ40vq
# g+pttCT7/lLXP0Np7Mg8BYiPFlPYw89AkpneyF9PSc3zDOpKJnUJAiZzpLWU3ViO
# 581Nnc1kR/th00RJRUfpFzrlKlhEYEKI6E0ThX9+ihFRiaXbZEUdxk0DbqXDlnsV
# /Xczj/RoCuIo0de/ZBZwOq+hANdKlGfRZh6IsVh8V7I6HK6/4QhnNWUgTubqkoss
# vf+0HKh2kEqFsUgwL5gikNpmJo5dhmjk3vvtq6BNRjSmX0jOQjhZX+kNNeiDeclx
# SYOS/u521LQZHkqaaxl5BavakriL9W4305d0ircIlGVIAFeek0fl5uxiFAIb26BW
# J0LM7hjvzXtHGCRflxz8Qwrggm2bQXQwx7MHfoTn90AnQL1Us/HCsnNEjyVeUEDE
# a+ZyAxIlsrSFGqbUHRfLVSchutSx14Yiuoe0w/RLhoaEr7BuUVMBBljKfVjj5h3z
# KQ==
# SIG # End signature block
