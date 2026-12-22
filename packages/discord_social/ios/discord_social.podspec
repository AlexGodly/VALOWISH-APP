Pod::Spec.new do |s|
  s.name             = 'discord_social'
  s.version          = '1.0.0'
  s.summary          = 'Discord Social SDK for VALOWISH (iPhone).'
  s.homepage         = 'https://alexgodly.github.io/VALOWISH/'
  s.license          = { :type => 'Proprietary', :text => 'Discord Social SDK, used under the Discord Social SDK Terms.' }
  s.author           = { 'Alex Godly' => 'alexgodly@users.noreply.github.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'Flutter'
  s.platform         = :ios, '15.1'
  s.swift_version    = '5.0'
  # The build unlocks the SDK here; without it VALOWISH simply has no phone Discord status.
  if File.exist?(File.join(__dir__, 'discord_partner_sdk.framework'))
    s.vendored_frameworks = 'discord_partner_sdk.framework'
  end
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES', 'EXCLUDED_ARCHS[sdk=iphonesimulator*]' => 'i386 x86_64 arm64' }
end
