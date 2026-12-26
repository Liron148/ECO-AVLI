#!/usr/bin/env ruby
# Rebuilds LoveNote.xcodeproj from the folders. Needed only after adding or removing files outside Xcode:
#   gem install xcodeproj && ruby scripts/generate_project.rb
require 'xcodeproj'
require 'fileutils'

ROOT = File.expand_path('..', __dir__)
Dir.chdir(ROOT)
PATH = 'LoveNote.xcodeproj'
FIREBASE = '13.3.0'

FileUtils.rm_rf(PATH)
project = Xcodeproj::Project.new(PATH)
project.root_object.development_region = 'he'
project.root_object.known_regions = %w[he Base]
project.root_object.attributes['LastUpgradeCheck'] = '2620'

config_group = project.new_group('Config', 'Config')
xcconfig = config_group.new_file('LoveNote.xcconfig')
project.build_configurations.each { |c| c.base_configuration_reference = xcconfig }

# Mirrors a folder as an Xcode group and returns its file references.
def mirror(parent, dir, refs = [])
  group = parent.new_group(File.basename(dir), File.basename(dir))
  Dir.children(dir).sort.each do |name|
    path = File.join(dir, name)
    next if name.start_with?('.') || name == 'GoogleService-Info.plist'
    if name.end_with?('.lproj')
      variant = group.new_variant_group('InfoPlist.strings')
      Dir.children(path).each do |f|
        ref = variant.new_file(File.join(name, f))
        ref.name = File.basename(name, '.lproj')
      end
      refs << variant
    elsif File.directory?(path) && !name.end_with?('.xcassets')
      mirror(group, path, refs)
    else
      refs << group.new_file(name)
    end
  end
  refs
end

shared = mirror(project.main_group, 'Shared')
app_files = mirror(project.main_group, 'App')
widget_files = mirror(project.main_group, 'Widget')
service_files = mirror(project.main_group, 'NotificationService')
test_files = mirror(project.main_group, 'Tests')
uitest_files = mirror(project.main_group, 'UITests')

def fill(target, refs)
  refs.each do |ref|
    name = ref.path || ref.name
    case name
    when /\.swift$/ then target.source_build_phase.add_file_reference(ref)
    when /Info\.plist$/, /\.entitlements$/, /\.md$/ then next
    else target.resources_build_phase.add_file_reference(ref)
    end
  end
end

app = project.new_target(:application, 'LoveNote', :ios, '17.0')
widget = project.new_target(:app_extension, 'LoveNoteWidget', :ios, '17.0')
service = project.new_target(:app_extension, 'LoveNoteNotifications', :ios, '17.0')
tests = project.new_target(:unit_test_bundle, 'LoveNoteTests', :ios, '17.0')
uitests = project.new_target(:ui_test_bundle, 'LoveNoteUITests', :ios, '17.0')

font = app_files.find { |f| f.path == 'GveretLevin-Regular.ttf' }
fill(app, shared + app_files)
fill(widget, shared + widget_files + [font])
fill(service, shared.reject { |f| f.path =~ /NoteFace|Theme|xcassets/ } + service_files)
fill(tests, test_files)
fill(uitests, uitest_files)

settings = {
  app => { 'PRODUCT_BUNDLE_IDENTIFIER' => '$(LN_BUNDLE_ID)', 'INFOPLIST_FILE' => 'App/Info.plist',
           'CODE_SIGN_ENTITLEMENTS' => 'App/LoveNote.entitlements', 'PRODUCT_NAME' => 'LoveNote',
           'ASSETCATALOG_COMPILER_APPICON_NAME' => 'AppIcon', 'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME' => 'AccentColor',
           'ENABLE_USER_SCRIPT_SANDBOXING' => 'NO', 'LD_RUNPATH_SEARCH_PATHS' => ['$(inherited)', '@executable_path/Frameworks'] },
  widget => { 'PRODUCT_BUNDLE_IDENTIFIER' => '$(LN_BUNDLE_ID).widget', 'INFOPLIST_FILE' => 'Widget/Info.plist',
              'CODE_SIGN_ENTITLEMENTS' => 'Widget/LoveNoteWidget.entitlements' },
  service => { 'PRODUCT_BUNDLE_IDENTIFIER' => '$(LN_BUNDLE_ID).notifications', 'INFOPLIST_FILE' => 'NotificationService/Info.plist',
               'CODE_SIGN_ENTITLEMENTS' => 'NotificationService/NotificationService.entitlements' },
  tests => { 'PRODUCT_BUNDLE_IDENTIFIER' => '$(LN_BUNDLE_ID).tests', 'GENERATE_INFOPLIST_FILE' => 'YES',
             'TEST_HOST' => '$(BUILT_PRODUCTS_DIR)/LoveNote.app/LoveNote', 'BUNDLE_LOADER' => '$(TEST_HOST)' },
  uitests => { 'PRODUCT_BUNDLE_IDENTIFIER' => '$(LN_BUNDLE_ID).uitests', 'GENERATE_INFOPLIST_FILE' => 'YES',
               'TEST_TARGET_NAME' => 'LoveNote' }
}
settings.each do |target, values|
  target.build_configurations.each do |c|
    # These come from the xcconfig; target-level defaults would hide them.
    %w[IPHONEOS_DEPLOYMENT_TARGET TARGETED_DEVICE_FAMILY SWIFT_VERSION CODE_SIGN_IDENTITY CODE_SIGN_STYLE DEVELOPMENT_TEAM].each { |k| c.build_settings.delete(k) }
    c.build_settings.merge!(values)
    c.build_settings['SKIP_INSTALL'] = 'YES' if target.product_type.include?('app-extension')
    c.build_settings['APPLICATION_EXTENSION_API_ONLY'] = 'YES' if target.product_type.include?('app-extension')
  end
end
project.build_configurations.each do |c|
  c.build_settings.delete('IPHONEOS_DEPLOYMENT_TARGET')
  c.build_settings['DEBUG_INFORMATION_FORMAT'] = c.name == 'Release' ? 'dwarf-with-dsym' : 'dwarf'
end

# Extensions live inside the app
embed = app.new_copy_files_build_phase('Embed Extensions')
embed.symbol_dst_subfolder_spec = :plug_ins
[widget, service].each do |t|
  app.add_dependency(t)
  file = embed.add_file_reference(t.product_reference)
  file.settings = { 'ATTRIBUTES' => ['RemoveHeadersOnCopy'] }
end
[tests, uitests].each { |t| t.add_dependency(app) }

copy = app.new_shell_script_build_phase('Copy Firebase configuration')
copy.always_out_of_date = '1'
copy.shell_script = <<~'SH'
  FILE="$SRCROOT/App/GoogleService-Info.plist"
  if [ -f "$FILE" ]; then
    cp "$FILE" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/"
  elif [ "$CONFIGURATION" = "Release" ]; then
    echo "error: App/GoogleService-Info.plist is missing. See docs/1-SETUP.md"; exit 1
  else
    echo "warning: App/GoogleService-Info.plist is missing. See docs/1-SETUP.md"
  fi
SH

# Firebase, through Swift Package Manager
package = project.new(Xcodeproj::Project::Object::XCRemoteSwiftPackageReference)
package.repositoryURL = 'https://github.com/firebase/firebase-ios-sdk'
package.requirement = { 'kind' => 'exactVersion', 'version' => FIREBASE }
project.root_object.package_references << package
products = %w[FirebaseAuth FirebaseCore FirebaseDatabase FirebaseFunctions FirebaseStorage]
products.each do |product|
  dep = project.new(Xcodeproj::Project::Object::XCSwiftPackageProductDependency)
  dep.product_name = product
  dep.package = package
  app.package_product_dependencies << dep
  build = project.new(Xcodeproj::Project::Object::PBXBuildFile)
  build.product_ref = dep
  app.frameworks_build_phase.files << build
end

project.save

scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(app, tests)
scheme.add_test_target(uitests)
scheme.save_as(PATH, 'LoveNote', true)
puts "#{PATH}: #{project.targets.map(&:name).join(', ')}"
