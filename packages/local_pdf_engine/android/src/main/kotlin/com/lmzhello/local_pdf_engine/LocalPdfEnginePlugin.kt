package com.lmzhello.local_pdf_engine

import android.content.Context
import com.tom_roush.pdfbox.android.PDFBoxResourceLoader
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.MethodCallHandler
import io.flutter.plugin.common.MethodChannel.Result
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

class LocalPdfEnginePlugin : FlutterPlugin, MethodCallHandler {
    private lateinit var channel: MethodChannel
    private lateinit var appContext: Context
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        appContext = binding.applicationContext
        PDFBoxResourceLoader.init(appContext)
        channel = MethodChannel(binding.binaryMessenger, "com.lmzhello.local_pdf_engine/methods")
        channel.setMethodCallHandler(this)
    }

    @Suppress("UNCHECKED_CAST")
    override fun onMethodCall(call: MethodCall, result: Result) {
        scope.launch {
            try {
                val payload: Map<String, Any?> = when (call.method) {
                    "getPdfInfo" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        PdfProcessor.getPdfInfo(inputPath)
                    }

                    "analyzePdf" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        PdfProcessor.analyzePdf(inputPath)
                    }

                    "extractText" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        PdfProcessor.extractText(inputPath)
                    }

                    "renderThumbnails" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputDir = call.argument<String>("outputDir")
                            ?: throw IllegalArgumentException("Missing outputDir")
                        val maxWidth = call.argument<Int>("maxWidth") ?: 300
                        PdfProcessor.renderThumbnails(inputPath, outputDir, maxWidth)
                    }

                    "organizePages" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val pageSpecs = call.argument<List<Map<String, Any>>>("pageSpecs")
                            ?: throw IllegalArgumentException("Missing pageSpecs")
                        PdfProcessor.organizePages(inputPath, outputPath, pageSpecs)
                    }

                    "imagesToPdf" -> {
                        val imagePaths = call.argument<List<String>>("imagePaths")
                            ?: throw IllegalArgumentException("Missing imagePaths")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val pageSizeMode = call.argument<String>("pageSizeMode") ?: "a4"
                        PdfProcessor.imagesToPdf(imagePaths, outputPath, pageSizeMode)
                    }

                    "pdfToImages" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputDir = call.argument<String>("outputDir")
                            ?: throw IllegalArgumentException("Missing outputDir")
                        val baseName = call.argument<String>("baseName") ?: "page"
                        val dpi = (call.argument<Number>("dpi")?.toFloat()) ?: 150f
                        val stitchLongImage = call.argument<Boolean>("stitchLongImage") ?: false
                        PdfProcessor.pdfToImages(inputPath, outputDir, baseName, dpi, stitchLongImage)
                    }

                    "addWatermark" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val text = call.argument<String>("text")
                            ?: throw IllegalArgumentException("Missing text")
                        val opacity = (call.argument<Number>("opacity")?.toFloat()) ?: 0.25f
                        val angleDegrees = (call.argument<Number>("angleDegrees")?.toFloat()) ?: -35f
                        val fontSize = (call.argument<Number>("fontSize")?.toFloat()) ?: 28f
                        val tiled = call.argument<Boolean>("tiled") ?: true
                        val colorHex = call.argument<String>("colorHex") ?: "#64748B"
                        PdfProcessor.addWatermark(
                            inputPath, outputPath, text, opacity, angleDegrees, fontSize, tiled, colorHex
                        )
                    }

                    "addPageNumbers" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val position = call.argument<String>("position") ?: "bottom_center"
                        val startNumber = call.argument<Int>("startNumber") ?: 1
                        val formatTemplate = call.argument<String>("formatTemplate") ?: "{n} / {total}"
                        PdfProcessor.addPageNumbers(
                            inputPath, outputPath, position, startNumber, formatTemplate
                        )
                    }

                    "stampSignature" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val signaturePngPath = call.argument<String>("signaturePngPath")
                            ?: throw IllegalArgumentException("Missing signaturePngPath")
                        val pageIndex = call.argument<Int>("pageIndex") ?: 0
                        val xRatio = (call.argument<Number>("xRatio")?.toFloat()) ?: 0.6f
                        val yRatio = (call.argument<Number>("yRatio")?.toFloat()) ?: 0.8f
                        val widthRatio = (call.argument<Number>("widthRatio")?.toFloat()) ?: 0.25f
                        PdfProcessor.stampSignature(
                            inputPath, outputPath, signaturePngPath, pageIndex, xRatio, yRatio, widthRatio
                        )
                    }

                    "encryptPdf" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val userPassword = call.argument<String>("userPassword") ?: ""
                        val ownerPassword = call.argument<String>("ownerPassword") ?: ""
                        val allowPrint = call.argument<Boolean>("allowPrint") ?: true
                        val allowCopy = call.argument<Boolean>("allowCopy") ?: false
                        PdfProcessor.encryptPdf(
                            inputPath, outputPath, userPassword, ownerPassword, allowPrint, allowCopy
                        )
                    }

                    "decryptPdf" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val password = call.argument<String>("password") ?: ""
                        PdfProcessor.decryptPdf(inputPath, outputPath, password)
                    }

                    "stripMetadata" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        PdfProcessor.stripMetadata(inputPath, outputPath)
                    }

                    "compressPdf" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        val preset = call.argument<String>("preset") ?: "balanced"
                        PdfProcessor.compressPdf(inputPath, outputPath, preset)
                    }

                    "splitPdf" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        val outputDir = call.argument<String>("outputDir")
                            ?: throw IllegalArgumentException("Missing outputDir")
                        val baseName = call.argument<String>("baseName") ?: "split"
                        val mode = call.argument<String>("mode") ?: "every_n"
                        val ranges = call.argument<String>("ranges")
                        val chunkSize = call.argument<Int>("chunkSize") ?: 5
                        PdfProcessor.splitPdf(
                            inputPath = inputPath,
                            outputDir = outputDir,
                            baseName = baseName,
                            mode = mode,
                            ranges = ranges,
                            chunkSize = chunkSize
                        )
                    }

                    "mergePdfs" -> {
                        val inputPaths = call.argument<List<String>>("inputPaths")
                            ?: throw IllegalArgumentException("Missing inputPaths")
                        val outputPath = call.argument<String>("outputPath")
                            ?: throw IllegalArgumentException("Missing outputPath")
                        PdfProcessor.mergePdfs(inputPaths, outputPath)
                    }

                    else -> {
                        withContext(Dispatchers.Main) {
                            result.notImplemented()
                        }
                        return@launch
                    }
                }

                withContext(Dispatchers.Main) {
                    result.success(payload)
                }
            } catch (e: Throwable) {
                withContext(Dispatchers.Main) {
                    result.error(
                        "PDF_ENGINE_ERROR",
                        e.message ?: e.javaClass.simpleName,
                        e.stackTraceToString()
                    )
                }
            }
        }
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        scope.cancel()
    }
}
