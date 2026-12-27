package com.eggplant.eggplant_markdown

import android.app.Activity
import android.content.Intent
import android.net.Uri
import androidx.documentfile.provider.DocumentFile
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.FileNotFoundException
import java.io.InputStream
import java.io.InputStreamReader
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val executor = Executors.newSingleThreadExecutor()
    // Confined to the executor. Reuse document IDs instead of listing every
    // ancestor again for every chapter title and image in the same tree.
    private var indexedTree: Uri? = null
    private val index = mutableMapOf<String, DocumentFile>()
    private var pending: MethodChannel.Result? = null
    private val openTree = 7301
    private val openFile = 7302

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.eggplant.markdown/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pickFolder", "pickFile" -> pick(call.method == "pickFolder", result)
                    "listMarkdownEntries", "readTextFile", "readBytes", "exists", "getLastModified" ->
                        background(result) { access(call) }
                    else -> result.notImplemented()
                }
            }
    }

    private fun background(result: MethodChannel.Result, task: () -> Any) {
        executor.execute {
            try {
                val value = task()
                runOnUiThread { result.success(value) }
            } catch (error: Exception) {
                runOnUiThread { result.error("storage", error.message, null) }
            }
        }
    }

    private fun pick(folder: Boolean, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "文件选择器已打开", null)
            return
        }
        val intent = Intent(if (folder) Intent.ACTION_OPEN_DOCUMENT_TREE else Intent.ACTION_OPEN_DOCUMENT)
        intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION)
        if (folder) {
            intent.addFlags(Intent.FLAG_GRANT_PREFIX_URI_PERMISSION)
        } else {
            intent.addCategory(Intent.CATEGORY_OPENABLE)
            // Providers may report .md as plain text or application/octet-stream.
            intent.type = "*/*"
        }
        pending = result
        try {
            startActivityForResult(intent, if (folder) openTree else openFile)
        } catch (error: Exception) {
            pending = null
            result.error("picker", error.message, null)
        }
    }

    @Deprecated("Uses the FlutterActivity result dispatcher")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != openTree && requestCode != openFile) {
            super.onActivityResult(requestCode, resultCode, data)
            return
        }
        val result = pending ?: return
        pending = null
        val uri = data?.data
        if (resultCode != Activity.RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        background(result) {
            val tree = requestCode == openTree
            val permission = runCatching {
                contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            // Some single-file providers grant read access only for this session.
            if (tree) permission.getOrThrow()
            val name = document(uri, tree).name ?: throw FileNotFoundException()
            mapOf("uri" to uri.toString(), "name" to name)
        }
    }

    private fun document(uri: Uri, tree: Boolean): DocumentFile =
        (if (tree) DocumentFile.fromTreeUri(this, uri) else DocumentFile.fromSingleUri(this, uri))
            ?: throw FileNotFoundException()

    private fun scan(folder: DocumentFile, prefix: String, files: MutableList<String>) {
        for (child in folder.listFiles()) {
            val name = child.name ?: continue
            if (name.startsWith(".") || name == "node_modules" || name == "build" || '/' in name) continue
            if (child.isDirectory) {
                scan(child, "$prefix$name/", files)
            } else {
                index[prefix + name] = child
                if (name.endsWith(".md", true) || name.endsWith(".markdown", true)) {
                    files.add(prefix + name)
                }
            }
        }
    }

    private fun findFile(root: DocumentFile, path: String): DocumentFile? {
        var target = root
        for (part in path.split('/')) {
            require(part.isNotEmpty() && part != "." && part != ".." && '\\' !in part)
            target = target.findFile(part) ?: return null
        }
        return target
    }

    private fun access(call: MethodCall): Any {
        val tree = call.argument<Boolean>("folder") == true
        val root = document(Uri.parse(call.argument<String>("uri")!!), tree)
        val name = call.argument<String>("name")!!
        if (tree && (indexedTree != root.uri || call.method == "listMarkdownEntries")) {
            index.clear()
            indexedTree = root.uri
        }
        if (call.method == "listMarkdownEntries") {
            if (!root.canRead()) throw FileNotFoundException(name)
            if (!tree) return listOf(name)
            val files = mutableListOf<String>()
            scan(root, "", files)
            return files
        }
        val path = call.argument<String>("relPath")!!
        require(tree || path == name)

        fun open(file: DocumentFile): Any? {
            if (!file.exists() || !file.canRead() || !file.isFile) return null
            return when (call.method) {
                "exists" -> true
                "getLastModified" -> file.lastModified()
                else -> contentResolver.openInputStream(file.uri)
            }
        }

        val cached = if (tree) index[path] else null
        val cachedResult = try {
            cached?.let { open(it) }
        } catch (_: Exception) {
            // A replacement may invalidate the document ID even when metadata still works.
            null
        }
        val value = cachedResult ?: run {
            if (cached != null) index.remove(path)
            val file = if (tree) findFile(root, path) else root
            val fresh = file?.let { open(it) }
            if (file == null || fresh == null) {
                if (call.method == "exists") return false
                throw FileNotFoundException(path)
            }
            if (tree) index[path] = file
            fresh
        }
        if (value !is InputStream) return value
        return value.use { stream ->
            if (call.method == "readBytes") stream.readBytes()
            else InputStreamReader(stream, Charsets.UTF_8.newDecoder()).readText().removePrefix("\uFEFF")
        }
    }

    override fun onDestroy() {
        executor.shutdown()
        super.onDestroy()
    }
}
