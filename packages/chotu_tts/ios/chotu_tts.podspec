Pod::Spec.new do |s|
  s.name = 'chotu_tts'
  s.version = '0.1.3'
  s.summary = 'Offline speech synthesis and playback for Flutter.'
  s.homepage = 'https://github.com/tyrchen/chotu-tts-rs'
  s.license = { :type => 'MITNC-1.0', :file => 'ChotuTTS-NOTICES.txt' }
  s.author = 'Chotu TTS contributors'
  s.source = { :path => '.' }
  s.source_files = 'Classes/**/*.{h,m}'
  s.public_header_files = 'Classes/*.h'
  s.vendored_frameworks = 'Frameworks/ChotuTTS.xcframework'
  s.resources = 'ChotuTTS-NOTICES.txt'
  s.frameworks = 'AVFoundation'
  s.dependency 'Flutter'
  s.platform = :ios, '15.0'
  s.static_framework = true
  s.pod_target_xcconfig = { 'DEFINES_MODULE' => 'YES' }
end
