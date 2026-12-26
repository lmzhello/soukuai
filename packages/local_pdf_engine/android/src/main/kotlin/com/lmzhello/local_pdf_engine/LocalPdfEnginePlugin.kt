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

    override fun onMethodCall(call: MethodCall, result: Result) {
        scope.launch {
            try {
                val payload: Map<String, Any?> = when (call.method) {
                    "getPdfInfo" -> {
                        val inputPath = call.argument<String>("inputPath")
                            ?: throw IllegalArgumentException("Missing inputPath")
                        PdfProcessor.getPdfInfo(inputPath)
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
