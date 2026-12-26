package com.lmzhello.local_pdf_engine

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.multipdf.PDFMergerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import java.io.File
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

object PdfProcessor {

    fun getPdfInfo(inputPath: String): Map<String, Any> {
        val file = File(inputPath)
        require(file.exists()) { "PDF 文件不存在: $inputPath" }
        PDDocument.load(file, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            return mapOf(
                "pageCount" to doc.numberOfPages,
                "sizeBytes" to file.length()
            )
        }
    }

    fun mergePdfs(inputPaths: List<String>, outputPath: String): Map<String, Any> {
        require(inputPaths.size >= 2) { "合并至少需要 2 个 PDF 文件" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        val merger = PDFMergerUtility()
        merger.destinationFileName = outFile.absolutePath
        for (path in inputPaths) {
            val f = File(path)
            require(f.exists()) { "待合并文件不存在: $path" }
            merger.addSource(f)
        }
        merger.mergeDocuments(MemoryUsageSetting.setupTempFileOnly())

        val totalPages = PDDocument.load(outFile, MemoryUsageSetting.setupTempFileOnly()).use {
            it.numberOfPages
        }
        return mapOf(
            "outputPath" to outFile.absolutePath,
            "totalPages" to totalPages,
            "sizeBytes" to outFile.length()
        )
    }

    fun splitPdf(
        inputPath: String,
        outputDir: String,
        baseName: String,
        mode: String,
        ranges: String?,
        chunkSize: Int
    ): Map<String, Any> {
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val targetDir = File(outputDir)
        targetDir.mkdirs()

        val outputPaths = mutableListOf<String>()
        var totalPages = 0

        PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { srcDoc ->
            totalPages = srcDoc.numberOfPages
            require(totalPages > 0) { "PDF 文件没有有效页面" }

            when (mode) {
                "single_pages" -> {
                    for (pageIndex in 0 until totalPages) {
                        val outFile = File(targetDir, "${baseName}_p${pageIndex + 1}.pdf")
                        writePages(srcDoc, listOf(pageIndex), outFile)
                        outputPaths.add(outFile.absolutePath)
                    }
                }

                "every_n" -> {
                    val step = max(1, chunkSize)
                    var part = 1
                    var start = 0
                    while (start < totalPages) {
                        val end = min(start + step, totalPages)
                        val pages = (start until end).toList()
                        val outFile = File(
                            targetDir,
                            "${baseName}_part${part}_p${start + 1}-${end}.pdf"
                        )
                        writePages(srcDoc, pages, outFile)
                        outputPaths.add(outFile.absolutePath)
                        start = end
                        part++
                    }
                }

                "extract_single" -> {
                    val parsedRanges = parsePageRanges(ranges, totalPages)
                    val flatPages = parsedRanges.flatten().distinct()
                    require(flatPages.isNotEmpty()) { "未解析到有效页码范围" }
                    val outFile = File(targetDir, "${baseName}_extracted.pdf")
                    writePages(srcDoc, flatPages, outFile)
                    outputPaths.add(outFile.absolutePath)
                }

                "ranges" -> {
                    val parsedRanges = parsePageRanges(ranges, totalPages)
                    require(parsedRanges.isNotEmpty()) { "请填写有效的页码范围，例如 1-3, 5, 7-9" }
                    parsedRanges.forEachIndexed { idx, pages ->
                        val label = if (pages.size == 1) {
                            "p${pages.first() + 1}"
                        } else {
                            "p${pages.first() + 1}-${pages.last() + 1}"
                        }
                        val outFile = File(targetDir, "${baseName}_part${idx + 1}_$label.pdf")
                        writePages(srcDoc, pages, outFile)
                        outputPaths.add(outFile.absolutePath)
                    }
                }

                else -> throw IllegalArgumentException("不支持的拆分模式: $mode")
            }
        }

        return mapOf(
            "outputPaths" to outputPaths,
            "totalPages" to totalPages
        )
    }

    fun compressPdf(inputPath: String, outputPath: String, preset: String): Map<String, Any> {
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        val originalBytes = srcFile.length()
        val pageCount: Int = when (preset) {
            "light" -> compressLightPreserveVector(srcFile, outFile)
            "extreme" -> compressByRasterizing(srcFile, outFile, targetDpi = 96f, jpegQuality = 0.45f)
            else -> compressByRasterizing(srcFile, outFile, targetDpi = 130f, jpegQuality = 0.68f)
        }

        var keptOriginal = false
        if (outFile.length() >= originalBytes && originalBytes > 0) {
            // If compression did not reduce size (e.g. already tiny pure-vector PDF), keep original bytes.
            srcFile.copyTo(outFile, overwrite = true)
            keptOriginal = true
        }

        return mapOf(
            "outputPath" to outFile.absolutePath,
            "originalBytes" to originalBytes,
            "compressedBytes" to outFile.length(),
            "pageCount" to pageCount,
            "keptOriginal" to keptOriginal
        )
    }

    private fun compressLightPreserveVector(srcFile: File, outFile: File): Int {
        PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            val pageCount = doc.numberOfPages
            val maxImageEdge = 1400

            for (page in doc.pages) {
                val resources = page.resources ?: continue
                val xObjectNames = resources.xObjectNames ?: continue
                for (name in xObjectNames) {
                    val xObject = try {
                        resources.getXObject(name)
                    } catch (_: Throwable) {
                        null
                    }
                    if (xObject is PDImageXObject) {
                        try {
                            val bmp = xObject.image ?: continue
                            val scaled = downscaleBitmapIfNeeded(bmp, maxImageEdge)
                            val jpeg = JPEGFactory.createFromImage(doc, scaled, 0.72f)
                            resources.put(name, jpeg)
                            if (scaled !== bmp) {
                                scaled.recycle()
                            }
                            bmp.recycle()
                        } catch (_: Throwable) {
                            // Keep original image if decoding fails for specialized color spaces
                        }
                    }
                }
            }
            doc.save(outFile)
            return pageCount
        }
    }

    private fun compressByRasterizing(
        srcFile: File,
        outFile: File,
        targetDpi: Float,
        jpegQuality: Float
    ): Int {
        val pfd = ParcelFileDescriptor.open(srcFile, ParcelFileDescriptor.MODE_READ_ONLY)
        pfd.use { descriptor ->
            val renderer = PdfRenderer(descriptor)
            renderer.use { pdfRenderer ->
                val pageCount = pdfRenderer.pageCount
                PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { outDoc ->
                    val scale = targetDpi / 72f
                    val maxDimension = 2200

                    for (index in 0 until pageCount) {
                        val page = pdfRenderer.openPage(index)
                        page.use { srcPage ->
                            val ptWidth = srcPage.width.toFloat()
                            val ptHeight = srcPage.height.toFloat()

                            var bmpWidth = max(1, (ptWidth * scale).roundToInt())
                            var bmpHeight = max(1, (ptHeight * scale).roundToInt())

                            val largest = max(bmpWidth, bmpHeight)
                            if (largest > maxDimension) {
                                val clampRatio = maxDimension.toFloat() / largest.toFloat()
                                bmpWidth = max(1, (bmpWidth * clampRatio).roundToInt())
                                bmpHeight = max(1, (bmpHeight * clampRatio).roundToInt())
                            }

                            val bitmap = Bitmap.createBitmap(
                                bmpWidth,
                                bmpHeight,
                                Bitmap.Config.ARGB_8888
                            )
                            try {
                                val canvas = Canvas(bitmap)
                                canvas.drawColor(Color.WHITE)
                                srcPage.render(
                                    bitmap,
                                    null,
                                    null,
                                    PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY
                                )

                                val outPage = PDPage(PDRectangle(ptWidth, ptHeight))
                                outDoc.addPage(outPage)
                                val pdImage = JPEGFactory.createFromImage(outDoc, bitmap, jpegQuality)
                                PDPageContentStream(outDoc, outPage).use { stream ->
                                    stream.drawImage(pdImage, 0f, 0f, ptWidth, ptHeight)
                                }
                            } finally {
                                bitmap.recycle()
                            }
                        }
                    }
                    outDoc.save(outFile)
                }
                return pageCount
            }
        }
    }

    private fun downscaleBitmapIfNeeded(bitmap: Bitmap, maxEdge: Int): Bitmap {
        val width = bitmap.width
        val height = bitmap.height
        val longest = max(width, height)
        if (longest <= maxEdge) {
            return bitmap
        }
        val ratio = maxEdge.toFloat() / longest.toFloat()
        val newW = max(1, (width * ratio).roundToInt())
        val newH = max(1, (height * ratio).roundToInt())
        return Bitmap.createScaledBitmap(bitmap, newW, newH, true)
    }

    private fun writePages(srcDoc: PDDocument, zeroBasedIndices: List<Int>, outFile: File) {
        PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { dstDoc ->
            for (idx in zeroBasedIndices) {
                if (idx in 0 until srcDoc.numberOfPages) {
                    dstDoc.importPage(srcDoc.getPage(idx))
                }
            }
            dstDoc.save(outFile)
        }
    }

    internal fun parsePageRanges(raw: String?, totalPages: Int): List<List<Int>> {
        if (raw.isNullOrBlank()) return emptyList()
        val result = mutableListOf<List<Int>>()
        val tokens = raw.split(',', '，', ';', '；')
        for (token in tokens) {
            val trimmed = token.trim()
            if (trimmed.isEmpty()) continue
            if (trimmed.contains('-')) {
                val parts = trimmed.split('-', limit = 2)
                val start = parts[0].trim().toIntOrNull()
                    ?: throw IllegalArgumentException("无效页码范围: $trimmed")
                val end = parts[1].trim().toIntOrNull()
                    ?: throw IllegalArgumentException("无效页码范围: $trimmed")
                require(start in 1..totalPages && end in 1..totalPages && start <= end) {
                    "页码范围超出文档总页数 (1-$totalPages): $trimmed"
                }
                result.add(((start - 1) until end).toList())
            } else {
                val pageNum = trimmed.toIntOrNull()
                    ?: throw IllegalArgumentException("无效页码: $trimmed")
                require(pageNum in 1..totalPages) {
                    "页码超出文档总页数 (1-$totalPages): $trimmed"
                }
                result.add(listOf(pageNum - 1))
            }
        }
        return result
    }
}
