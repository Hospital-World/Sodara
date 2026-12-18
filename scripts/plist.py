import plistlib,sys
doc=['com.adobe.pdf','org.openxmlformats.wordprocessingml.document','public.jpeg','public.png','public.tiff','public.heic','com.microsoft.bmp','org.webmproject.webp','public.json']
plist=dict(CFBundleIdentifier='app.sodara.studio',CFBundleName='Sodara',CFBundleDisplayName='Sodara',
    CFBundleExecutable='Sodara',CFBundlePackageType='APPL',CFBundleVersion='24',CFBundleShortVersionString='1.0.0',SodaraReleaseChannel='rc.1',
    CFBundleIconFile='SodaraFold.icns',CFBundleDevelopmentRegion='zh_CN',NSPrincipalClass='NSApplication',
    LSMinimumSystemVersion='14.4',NSHighResolutionCapable=True,
    CFBundleDocumentTypes=[dict(CFBundleTypeName='Sodara Document',CFBundleTypeRole='Viewer',LSHandlerRank='Alternate',LSItemContentTypes=doc)])
with open(sys.argv[1],'wb') as f:plistlib.dump(plist,f)
