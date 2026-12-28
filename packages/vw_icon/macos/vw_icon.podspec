Pod::Spec.new do |s|
  s.name             = 'vw_icon'
  s.version          = '1.0.0'
  s.summary          = 'The picked VALOWISH icon.'
  s.homepage         = 'https://alexgodly.github.io/VALOWISH/'
  s.license          = { :type => 'Proprietary', :text => 'Part of VALOWISH.' }
  s.author           = { 'Alex Godly' => 'alexgodly@users.noreply.github.com' }
  s.source           = { :path => '.' }
  s.source_files     = 'Classes/**/*'
  s.dependency 'FlutterMacOS'
  s.platform         = :osx, '10.14'
  s.swift_version    = '5.0'
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
