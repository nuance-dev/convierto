# Convierto - A Free macOS Native File Converter

> New: [**Muestro**](https://github.com/nuance-dev/muestro) opens any file, on Mac, Windows, Linux and in the [browser](https://nuance-dev.github.io/muestro/desk/). Free and open source.

A powerful, native macOS app that intelligently converts files while maintaining quality. Built with SwiftUI for optimal performance and a seamless user experience.

![convierto-banner](https://github.com/user-attachments/assets/df5a1c1f-bc31-4a70-bacb-f9460d0b7fb1)

## ✨ Features

### File support

Choose images, PDFs, movies or audio that macOS can read. Available outputs depend on the input, installed encoders and media tracks.

| Input | Outputs |
| --- | --- |
| Image | Image I/O formats or PDF. Animated GIFs export their first frame. |
| PDF | PNG, JPEG or TIFF. Multiple pages become a folder of numbered images. Pages render at 144 dpi with white JPEG backgrounds and transparent PNG or TIFF backgrounds. |
| Movie | MP4 or MOV, extracted audio, or the first frame as PNG, JPEG or TIFF |
| Audio | M4A or WAV, MP4 visualization, or a waveform image |

### Earlier release demo

https://github.com/user-attachments/assets/c2dea2d9-8a25-4b5f-902a-5aeca3aafce2



### Core Features

- **Smart Conversion**: Intelligent format detection and optimal conversion settings
- **Batch Processing**: Convert up to two files at once
- **Progress and recovery**: Stop a batch, retry failed files and save successful results independently
- **Format Preview**: Visual preview of input and output formats
- **Drag & Drop**: Intuitive file handling with drag and drop support
- **Dark Mode**: Seamless integration with macOS appearance settings
- **Native Performance**: Built with SwiftUI for optimal macOS integration
- **Secure**: Sandboxed for enhanced security

## 💻 Requirements

- macOS 14.0 or later
- Apple Silicon or Intel processor

## 🚀 Getting Started

1. Download the latest version from the [releases page](https://github.com/nuance-dev/Convierto/releases)
2. Open the app
3. In the development build, drop files anywhere in the window or press **⌘O**. Add more files the same way.
4. Choose an output for each file. **⌘K** shows formats shared by all pending files. Before import, it sets a preference for compatible files.
5. Press **Return** to convert. **Esc** stops the batch and keeps completed results.
6. Press **⌘S** to save ready results. A batch uses one folder and numbers duplicate names. Use the row actions to save individually or reveal saved files in Finder.

## 🛠 Technical Details

- Built with SwiftUI and modern Apple frameworks
- Sandboxed for security
- Optimized for Apple Silicon
- Uses native macOS media processing capabilities

### Verification

Run the queue and filesystem checks with Swift 5.9 or later from the repository root.

```sh
swiftc Convierto/Processor/ConversionQueue.swift Tests/ConversionQueueTests.swift -o queue-tests
./queue-tests
```

On a Mac with Xcode and a graphical session, run `Tests/check-native.sh` to check JPEG, TIFF, PDF, WAV, M4A, MOV, MP4 and retry behavior using generated files. MP3 output is disabled because AVAssetWriter cannot create that container. It saves light and dark captures of the hosted SwiftUI content in a new temporary directory. Check Finder drops, sandbox permissions, save panels, VoiceOver and media codecs in the signed application separately.

## 🔮 Coming Soon

- Additional format support
- Advanced conversion settings
- Preset management
- Workflow automation

## 🤝 Contributing

We welcome contributions! Please see our [Contributing Guidelines](CONTRIBUTING.md) for details.

## 📝 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 🔗 Links

- Website: [Nuance](https://nuanc.me)
- Issues: [GitHub Issues](https://github.com/nuance-dev/Convierto/issues)
- Updates: [@NuanceDev](https://twitter.com/Nuancedev)
