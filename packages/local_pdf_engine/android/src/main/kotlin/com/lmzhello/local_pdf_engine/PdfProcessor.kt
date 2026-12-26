package com.lmzhello.local_pdf_engine

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.pdf.PdfRenderer
import android.os.ParcelFileDescriptor
import com.tom_roush.pdfbox.io.MemoryUsageSetting
import com.tom_roush.pdfbox.multipdf.PDFMergerUtility
import com.tom_roush.pdfbox.pdmodel.PDDocument
import com.tom_roush.pdfbox.pdmodel.PDDocumentInformation
import com.tom_roush.pdfbox.pdmodel.PDPage
import com.tom_roush.pdfbox.pdmodel.PDPageContentStream
import com.tom_roush.pdfbox.pdmodel.common.PDRectangle
import com.tom_roush.pdfbox.pdmodel.encryption.AccessPermission
import com.tom_roush.pdfbox.pdmodel.encryption.StandardProtectionPolicy
import com.tom_roush.pdfbox.pdmodel.graphics.image.JPEGFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.LosslessFactory
import com.tom_roush.pdfbox.pdmodel.graphics.image.PDImageXObject
import com.tom_roush.pdfbox.text.PDFTextStripper
import java.io.File
import java.io.FileOutputStream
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

    fun analyzePdf(inputPath: String): Map<String, Any> {
        val file = File(inputPath)
        require(file.exists()) { "PDF 文件不存在: $inputPath" }
        val totalBytes = file.length()

        PDDocument.load(file, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            val pageCount = doc.numberOfPages
            val isEncrypted = doc.isEncrypted
            var imageCount = 0
            var estimatedImageBytes = 0L

            for (page in doc.pages) {
                val resources = page.resources ?: continue
                val names = resources.xObjectNames ?: continue
                for (name in names) {
                    val obj = try {
                        resources.getXObject(name)
                    } catch (_: Throwable) {
                        null
                    }
                    if (obj is PDImageXObject) {
                        imageCount++
                        estimatedImageBytes += try {
                            obj.stream.length.toLong()
                        } catch (_: Throwable) {
                            0L
                        }
                    }
                }
            }

            val sampleText = try {
                val stripper = PDFTextStripper().apply {
                    startPage = 1
                    endPage = min(3, max(1, pageCount))
                }
                stripper.getText(doc).trim()
            } catch (_: Throwable) {
                ""
            }
            val hasSelectableText = sampleText.length >= 20

            val info = doc.documentInformation
            val author = info?.author ?: ""
            val creator = info?.creator ?: ""
            val producer = info?.producer ?: ""

            val imageRatio = if (totalBytes > 0) {
                min(1.0, estimatedImageBytes.toDouble() / totalBytes.toDouble())
            } else {
                0.0
            }

            val recommendation = when {
                totalBytes < 300 * 1024 -> "文件已经很小，无需额外压缩。"
                !hasSelectableText && imageCount > 0 -> "检测到纯图片/扫描版 PDF，推荐使用「均衡压缩」或「极致压缩」，通常可缩减 50%~80% 体积。"
                imageRatio >= 0.45 -> "内嵌图片占比较高，若需保留文字可复制推荐使用「轻度压缩」，追求更小体积可选「均衡压缩」。"
                else -> "文档以矢量文字为主，推荐使用「轻度压缩」以保持文字锐利清晰。"
            }

            return mapOf(
                "pageCount" to pageCount,
                "sizeBytes" to totalBytes,
                "isEncrypted" to isEncrypted,
                "imageCount" to imageCount,
                "estimatedImageBytes" to estimatedImageBytes,
                "hasSelectableText" to hasSelectableText,
                "author" to author,
                "creator" to creator,
                "producer" to producer,
                "recommendation" to recommendation
            )
        }
    }

    fun extractText(inputPath: String): Map<String, Any> {
        val file = File(inputPath)
        require(file.exists()) { "PDF 文件不存在: $inputPath" }
        PDDocument.load(file, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            val stripper = PDFTextStripper()
            val text = stripper.getText(doc).trim()
            return mapOf(
                "text" to text,
                "pageCount" to doc.numberOfPages,
                "charCount" to text.length
            )
        }
    }

    fun renderThumbnails(
        inputPath: String,
        outputDir: String,
        maxWidth: Int
    ): Map<String, Any> {
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val targetDir = File(outputDir)
        targetDir.mkdirs()

        val paths = mutableListOf<String>()
        val pfd = ParcelFileDescriptor.open(srcFile, ParcelFileDescriptor.MODE_READ_ONLY)
        pfd.use { descriptor ->
            PdfRenderer(descriptor).use { renderer ->
                val count = renderer.pageCount
                val targetW = max(120, min(maxWidth, 600))
                for (i in 0 until count) {
                    renderer.openPage(i).use { page ->
                        val ratio = targetW.toFloat() / max(1, page.width).toFloat()
                        val bmpW = max(1, (page.width * ratio).roundToInt())
                        val bmpH = max(1, (page.height * ratio).roundToInt())
                        val bmp = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
                        try {
                            val canvas = Canvas(bmp)
                            canvas.drawColor(Color.WHITE)
                            page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                            val outFile = File(targetDir, "thumb_${i + 1}.jpg")
                            FileOutputStream(outFile).use { fos ->
                                bmp.compress(Bitmap.CompressFormat.JPEG, 80, fos)
                            }
                            paths.add(outFile.absolutePath)
                        } finally {
                            bmp.recycle()
                        }
                    }
                }
                return mapOf(
                    "thumbnailPaths" to paths,
                    "pageCount" to count
                )
            }
        }
    }

    fun organizePages(
        inputPath: String,
        outputPath: String,
        pageSpecs: List<Map<String, Any>>
    ): Map<String, Any> {
        require(pageSpecs.isNotEmpty()) { "至少需要保留 1 页" }
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { srcDoc ->
            PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { dstDoc ->
                for (spec in pageSpecs) {
                    val idx = (spec["pageIndex"] as Number).toInt()
                    val extraRotation = (spec["rotation"] as? Number)?.toInt() ?: 0
                    if (idx in 0 until srcDoc.numberOfPages) {
                        val imported = dstDoc.importPage(srcDoc.getPage(idx))
                        if (extraRotation != 0) {
                            val newRot = ((imported.rotation + extraRotation) % 360 + 360) % 360
                            imported.rotation = newRot
                        }
                    }
                }
                dstDoc.save(outFile)
                return mapOf(
                    "outputPath" to outFile.absolutePath,
                    "pageCount" to dstDoc.numberOfPages,
                    "sizeBytes" to outFile.length()
                )
            }
        }
    }

    fun imagesToPdf(
        imagePaths: List<String>,
        outputPath: String,
        pageSizeMode: String
    ): Map<String, Any> {
        require(imagePaths.isNotEmpty()) { "请至少选择 1 张图片" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        PDDocument(MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            var addedPages = 0
            for (imgPath in imagePaths) {
                val imgFile = File(imgPath)
                if (!imgFile.exists()) continue

                val rawBmp = decodeSampledBitmap(imgFile, maxEdge = 2000) ?: continue
                try {
                    val pdImage = JPEGFactory.createFromImage(doc, rawBmp, 0.85f)
                    if (pageSizeMode == "fit") {
                        val w = rawBmp.width.toFloat() * 0.75f
                        val h = rawBmp.height.toFloat() * 0.75f
                        val page = PDPage(PDRectangle(w, h))
                        doc.addPage(page)
                        PDPageContentStream(doc, page).use { stream ->
                            stream.drawImage(pdImage, 0f, 0f, w, h)
                        }
                    } else {
                        val isLandscape = rawBmp.width > rawBmp.height
                        val rect = if (isLandscape) {
                            PDRectangle(PDRectangle.A4.height, PDRectangle.A4.width)
                        } else {
                            PDRectangle.A4
                        }
                        val margin = 24f
                        val availW = rect.width - margin * 2
                        val availH = rect.height - margin * 2
                        val scale = min(availW / rawBmp.width.toFloat(), availH / rawBmp.height.toFloat())
                        val drawW = rawBmp.width.toFloat() * scale
                        val drawH = rawBmp.height.toFloat() * scale
                        val x = (rect.width - drawW) / 2f
                        val y = (rect.height - drawH) / 2f

                        val page = PDPage(rect)
                        doc.addPage(page)
                        PDPageContentStream(doc, page).use { stream ->
                            stream.drawImage(pdImage, x, y, drawW, drawH)
                        }
                    }
                    addedPages++
                } finally {
                    rawBmp.recycle()
                }
            }
            require(addedPages > 0) { "未能读取有效图片" }
            doc.save(outFile)
            return mapOf(
                "outputPath" to outFile.absolutePath,
                "pageCount" to addedPages,
                "sizeBytes" to outFile.length()
            )
        }
    }

    fun pdfToImages(
        inputPath: String,
        outputDir: String,
        baseName: String,
        dpi: Float,
        stitchLongImage: Boolean
    ): Map<String, Any> {
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val targetDir = File(outputDir)
        targetDir.mkdirs()

        val outputPaths = mutableListOf<String>()
        val scale = max(72f, min(dpi, 220f)) / 72f

        val pfd = ParcelFileDescriptor.open(srcFile, ParcelFileDescriptor.MODE_READ_ONLY)
        pfd.use { descriptor ->
            PdfRenderer(descriptor).use { renderer ->
                val pageCount = renderer.pageCount
                require(pageCount > 0) { "PDF 没有可导出的页面" }

                if (!stitchLongImage) {
                    for (i in 0 until pageCount) {
                        renderer.openPage(i).use { page ->
                            var w = max(1, (page.width * scale).roundToInt())
                            var h = max(1, (page.height * scale).roundToInt())
                            val maxEdge = 2200
                            if (max(w, h) > maxEdge) {
                                val r = maxEdge.toFloat() / max(w, h).toFloat()
                                w = max(1, (w * r).roundToInt())
                                h = max(1, (h * r).roundToInt())
                            }
                            val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                            try {
                                val canvas = Canvas(bmp)
                                canvas.drawColor(Color.WHITE)
                                page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                val outFile = File(targetDir, "${baseName}_p${i + 1}.jpg")
                                FileOutputStream(outFile).use { fos ->
                                    bmp.compress(Bitmap.CompressFormat.JPEG, 90, fos)
                                }
                                outputPaths.add(outFile.absolutePath)
                            } finally {
                                bmp.recycle()
                            }
                        }
                    }
                } else {
                    val targetW = 1080
                    val maxTotalHeight = 14000
                    val pageBitmaps = mutableListOf<Bitmap>()
                    var totalHeight = 0

                    try {
                        for (i in 0 until pageCount) {
                            renderer.openPage(i).use { page ->
                                val ratio = targetW.toFloat() / max(1, page.width).toFloat()
                                val h = max(1, (page.height * ratio).roundToInt())
                                if (totalHeight + h > maxTotalHeight && pageBitmaps.isNotEmpty()) {
                                    // Flush current chunk as a long image so we never OOM on 100-page PDFs.
                                    val chunkFile = File(
                                        targetDir,
                                        "${baseName}_long_${outputPaths.size + 1}.jpg"
                                    )
                                    writeStitchedBitmap(pageBitmaps, targetW, totalHeight, chunkFile)
                                    outputPaths.add(chunkFile.absolutePath)
                                    pageBitmaps.forEach { it.recycle() }
                                    pageBitmaps.clear()
                                    totalHeight = 0
                                }
                                val bmp = Bitmap.createBitmap(targetW, h, Bitmap.Config.ARGB_8888)
                                val canvas = Canvas(bmp)
                                canvas.drawColor(Color.WHITE)
                                page.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                pageBitmaps.add(bmp)
                                totalHeight += h
                            }
                        }
                        if (pageBitmaps.isNotEmpty()) {
                            val suffix = if (outputPaths.isEmpty()) "long" else "long_${outputPaths.size + 1}"
                            val chunkFile = File(targetDir, "${baseName}_$suffix.jpg")
                            writeStitchedBitmap(pageBitmaps, targetW, totalHeight, chunkFile)
                            outputPaths.add(chunkFile.absolutePath)
                        }
                    } finally {
                        pageBitmaps.forEach { if (!it.isRecycled) it.recycle() }
                    }
                }

                return mapOf(
                    "outputPaths" to outputPaths,
                    "pageCount" to pageCount
                )
            }
        }
    }

    private fun writeStitchedBitmap(
        bitmaps: List<Bitmap>,
        width: Int,
        totalHeight: Int,
        outFile: File
    ) {
        val stitched = Bitmap.createBitmap(width, max(1, totalHeight), Bitmap.Config.ARGB_8888)
        try {
            val canvas = Canvas(stitched)
            canvas.drawColor(Color.WHITE)
            var y = 0f
            for (bmp in bitmaps) {
                canvas.drawBitmap(bmp, 0f, y, null)
                y += bmp.height.toFloat()
            }
            FileOutputStream(outFile).use { fos ->
                stitched.compress(Bitmap.CompressFormat.JPEG, 88, fos)
            }
        } finally {
            stitched.recycle()
        }
    }

    fun addWatermark(
        inputPath: String,
        outputPath: String,
        text: String,
        opacity: Float,
        angleDegrees: Float,
        fontSize: Float,
        tiled: Boolean,
        colorHex: String
    ): Map<String, Any> {
        require(text.isNotBlank()) { "水印文字不能为空" }
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        val parsedColor = try {
            Color.parseColor(colorHex)
        } catch (_: Throwable) {
            Color.parseColor("#64748B")
        }
        val alphaInt = (opacity.coerceIn(0.05f, 1.0f) * 255).roundToInt()
        val wmColor = Color.argb(
            alphaInt,
            Color.red(parsedColor),
            Color.green(parsedColor),
            Color.blue(parsedColor)
        )

        PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            val wmCache = mutableMapOf<String, PDImageXObject>()
            for (page in doc.pages) {
                val box = page.mediaBox ?: PDRectangle.A4
                val ptW = box.width
                val ptH = box.height
                val key = "${ptW.roundToInt()}x${ptH.roundToInt()}"

                val wmImage = wmCache.getOrPut(key) {
                    val bmp = renderWatermarkOverlayBitmap(
                        ptWidth = ptW,
                        ptHeight = ptH,
                        text = text,
                        color = wmColor,
                        angleDegrees = angleDegrees,
                        fontSizePt = fontSize,
                        tiled = tiled
                    )
                    try {
                        LosslessFactory.createFromImage(doc, bmp)
                    } finally {
                        bmp.recycle()
                    }
                }

                PDPageContentStream(
                    doc,
                    page,
                    PDPageContentStream.AppendMode.APPEND,
                    true,
                    true
                ).use { stream ->
                    stream.drawImage(wmImage, 0f, 0f, ptW, ptH)
                }
            }
            doc.save(outFile)
            return mapOf(
                "outputPath" to outFile.absolutePath,
                "pageCount" to doc.numberOfPages,
                "sizeBytes" to outFile.length()
            )
        }
    }

    private fun renderWatermarkOverlayBitmap(
        ptWidth: Float,
        ptHeight: Float,
        text: String,
        color: Int,
        angleDegrees: Float,
        fontSizePt: Float,
        tiled: Boolean
    ): Bitmap {
        val scale = 1.5f
        val bmpW = max(200, min(1400, (ptWidth * scale).roundToInt()))
        val bmpH = max(200, min(1800, (ptHeight * scale).roundToInt()))
        val actualScale = bmpW.toFloat() / max(1f, ptWidth)

        val bmp = Bitmap.createBitmap(bmpW, bmpH, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = max(14f, fontSizePt) * actualScale
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.BOLD)
            textAlign = Paint.Align.CENTER
        }

        if (!tiled) {
            canvas.save()
            canvas.translate(bmpW / 2f, bmpH / 2f)
            canvas.rotate(angleDegrees)
            canvas.drawText(text, 0f, paint.textSize / 3f, paint)
            canvas.restore()
        } else {
            val textW = max(120f, paint.measureText(text))
            val stepX = (textW * 1.45f).roundToInt().coerceAtLeast(180)
            val stepY = (paint.textSize * 4.5f).roundToInt().coerceAtLeast(160)
            for (y in -bmpH / 2 until bmpH + bmpH / 2 step stepY) {
                for (x in -bmpW / 2 until bmpW + bmpW / 2 step stepX) {
                    canvas.save()
                    canvas.translate(x.toFloat(), y.toFloat())
                    canvas.rotate(angleDegrees)
                    canvas.drawText(text, 0f, 0f, paint)
                    canvas.restore()
                }
            }
        }
        return bmp
    }

    fun addPageNumbers(
        inputPath: String,
        outputPath: String,
        position: String,
        startNumber: Int,
        formatTemplate: String
    ): Map<String, Any> {
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            val total = doc.numberOfPages
            for (idx in 0 until total) {
                val page = doc.getPage(idx)
                val box = page.mediaBox ?: PDRectangle.A4
                val num = startNumber + idx
                val label = formatTemplate
                    .replace("{n}", num.toString())
                    .replace("{total}", (startNumber + total - 1).toString())

                val bmp = renderLabelBitmap(label, textSizePx = 30f, color = Color.DKGRAY)
                try {
                    val img = LosslessFactory.createFromImage(doc, bmp)
                    val drawW = bmp.width / 2.2f
                    val drawH = bmp.height / 2.2f
                    val marginX = 28f
                    val marginY = 20f

                    val x = when (position) {
                        "bottom_left", "top_left" -> marginX
                        "bottom_right", "top_right" -> max(marginX, box.width - drawW - marginX)
                        else -> (box.width - drawW) / 2f
                    }
                    val y = when (position) {
                        "top_left", "top_center", "top_right" -> max(marginY, box.height - drawH - marginY)
                        else -> marginY
                    }

                    PDPageContentStream(
                        doc,
                        page,
                        PDPageContentStream.AppendMode.APPEND,
                        true,
                        true
                    ).use { stream ->
                        stream.drawImage(img, x, y, drawW, drawH)
                    }
                } finally {
                    bmp.recycle()
                }
            }
            doc.save(outFile)
            return mapOf(
                "outputPath" to outFile.absolutePath,
                "pageCount" to total,
                "sizeBytes" to outFile.length()
            )
        }
    }

    private fun renderLabelBitmap(text: String, textSizePx: Float, color: Int): Bitmap {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.color = color
            textSize = textSizePx
            typeface = Typeface.create(Typeface.SANS_SERIF, Typeface.NORMAL)
        }
        val textW = paint.measureText(text)
        val fm = paint.fontMetrics
        val pad = 12
        val w = max(20, (textW + pad * 2).roundToInt())
        val h = max(20, ((fm.descent - fm.ascent) + pad * 2).roundToInt())
        val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bmp)
        canvas.drawText(text, pad.toFloat(), pad - fm.ascent, paint)
        return bmp
    }

    fun stampSignature(
        inputPath: String,
        outputPath: String,
        signaturePngPath: String,
        pageIndex: Int,
        xRatio: Float,
        yRatio: Float,
        widthRatio: Float
    ): Map<String, Any> {
        val srcFile = File(inputPath)
        val sigFile = File(signaturePngPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        require(sigFile.exists()) { "签名图片不存在: $signaturePngPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        val sigBmp = BitmapFactory.decodeFile(sigFile.absolutePath)
            ?: throw IllegalArgumentException("无法解析签名图片")

        try {
            PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
                val targetIndex = pageIndex.coerceIn(0, max(0, doc.numberOfPages - 1))
                val page = doc.getPage(targetIndex)
                val box = page.mediaBox ?: PDRectangle.A4

                val drawW = (box.width * widthRatio.coerceIn(0.08f, 0.7f))
                val aspect = sigBmp.height.toFloat() / max(1, sigBmp.width).toFloat()
                val drawH = drawW * aspect

                // yRatio is from top (0.0 = top, 1.0 = bottom); PDF coordinates have origin at bottom-left.
                val drawX = (box.width * xRatio).coerceIn(0f, max(0f, box.width - drawW))
                val drawY = (box.height * (1f - yRatio) - drawH).coerceIn(0f, max(0f, box.height - drawH))

                val pdImg = LosslessFactory.createFromImage(doc, sigBmp)
                PDPageContentStream(
                    doc,
                    page,
                    PDPageContentStream.AppendMode.APPEND,
                    true,
                    true
                ).use { stream ->
                    stream.drawImage(pdImg, drawX, drawY, drawW, drawH)
                }

                doc.save(outFile)
                return mapOf(
                    "outputPath" to outFile.absolutePath,
                    "pageCount" to doc.numberOfPages,
                    "sizeBytes" to outFile.length()
                )
            }
        } finally {
            sigBmp.recycle()
        }
    }

    fun encryptPdf(
        inputPath: String,
        outputPath: String,
        userPassword: String,
        ownerPassword: String,
        allowPrint: Boolean,
        allowCopy: Boolean
    ): Map<String, Any> {
        require(userPassword.isNotEmpty() || ownerPassword.isNotEmpty()) {
            "请至少设置打开密码或权限密码"
        }
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            val ap = AccessPermission().apply {
                setCanPrint(allowPrint)
                setCanExtractContent(allowCopy)
                setCanModify(false)
            }
            val effectiveOwner = ownerPassword.ifEmpty { userPassword }
            val policy = StandardProtectionPolicy(effectiveOwner, userPassword, ap).apply {
                encryptionKeyLength = 128
                setPermissions(ap)
            }
            doc.protect(policy)
            doc.save(outFile)
            return mapOf(
                "outputPath" to outFile.absolutePath,
                "pageCount" to doc.numberOfPages,
                "sizeBytes" to outFile.length()
            )
        }
    }

    fun decryptPdf(
        inputPath: String,
        outputPath: String,
        password: String
    ): Map<String, Any> {
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        PDDocument.load(srcFile, password, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            doc.isAllSecurityToBeRemoved = true
            doc.save(outFile)
            return mapOf(
                "outputPath" to outFile.absolutePath,
                "pageCount" to doc.numberOfPages,
                "sizeBytes" to outFile.length()
            )
        }
    }

    fun stripMetadata(inputPath: String, outputPath: String): Map<String, Any> {
        val srcFile = File(inputPath)
        require(srcFile.exists()) { "PDF 文件不存在: $inputPath" }
        val outFile = File(outputPath)
        outFile.parentFile?.mkdirs()

        PDDocument.load(srcFile, MemoryUsageSetting.setupTempFileOnly()).use { doc ->
            doc.documentInformation = PDDocumentInformation()
            doc.documentCatalog.metadata = null
            doc.save(outFile)
            return mapOf(
                "outputPath" to outFile.absolutePath,
                "pageCount" to doc.numberOfPages,
                "sizeBytes" to outFile.length()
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

    private fun decodeSampledBitmap(file: File, maxEdge: Int): Bitmap? {
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(file.absolutePath, boundsOpts)
        var inSample = 1
        var w = boundsOpts.outWidth
        var h = boundsOpts.outHeight
        while (max(w, h) > maxEdge * 2) {
            w /= 2
            h /= 2
            inSample *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = inSample }
        val bmp = BitmapFactory.decodeFile(file.absolutePath, opts) ?: return null
        val scaled = downscaleBitmapIfNeeded(bmp, maxEdge)
        if (scaled !== bmp) {
            bmp.recycle()
        }
        return scaled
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
