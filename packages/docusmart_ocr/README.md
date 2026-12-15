# docusmart_ocr

DocuSmart's private, on-device OCR plugin. Nothing is sent over the network.

| Engine | Android | iOS |
|---|---|---|
| `latin` (English) | Google ML Kit text recognition, bundled model (`com.google.mlkit:text-recognition`) | Apple Vision (`VNRecognizeTextRequest`) |
| `tesseract` (Tamil, mixed) | Tesseract4Android (Tesseract 5) | SwiftyTesseract 4.0.1 (Tesseract 4.1) |

The app supplies the `.traineddata` files: `tessdataDir` is a folder that
contains a `tessdata` subfolder.

Third-party licences: ML Kit (Google APIs Terms), Tesseract4Android
(Apache-2.0), SwiftyTesseract (MIT), libtesseract / Tesseract (Apache-2.0),
Leptonica (BSD-2-Clause).
