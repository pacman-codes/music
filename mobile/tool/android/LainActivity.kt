package ink.soodoo.lain

import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.content.FileProvider
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.MessageDigest

class LainActivity : AudioServiceActivity() {
    @Suppress("DEPRECATION")
    private fun flags(): Int =
        if (Build.VERSION.SDK_INT >= 28) PackageManager.GET_SIGNING_CERTIFICATES
        else PackageManager.GET_SIGNATURES

    @Suppress("DEPRECATION")
    private fun version(p: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= 28) p.longVersionCode else p.versionCode.toLong()

    @Suppress("DEPRECATION")
    private fun signers(p: PackageInfo): Set<String> {
        val certs = if (Build.VERSION.SDK_INT >= 28) p.signingInfo?.apkContentsSigners else p.signatures
        return certs?.map { MessageDigest.getInstance("SHA-256").digest(it.toByteArray()).joinToString("") { b -> "%02x".format(b.toInt() and 0xff) } }?.toSet() ?: emptySet()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "lain/update").setMethodCallHandler { call, result ->
            try {
                @Suppress("DEPRECATION")
                val installed = packageManager.getPackageInfo(packageName, flags())
                when (call.method) {
                    "info" -> result.success(mapOf("package" to packageName, "version" to installed.versionName, "version_code" to version(installed), "signer_sha256" to signers(installed).singleOrNull()))
                    "install" -> {
                        val code = call.argument<Number>("version_code")?.toLong()
                        val signer = call.argument<String>("signer_sha256")
                        val file = File(cacheDir, "lain-updates/update.apk")
                        if (!file.isFile || code == null || code <= version(installed)) {
                            result.error("invalid_update", "Missing or obsolete update", null)
                        } else {
                            @Suppress("DEPRECATION")
                            val candidate = packageManager.getPackageArchiveInfo(file.absolutePath, flags())
                            if (candidate == null || candidate.packageName != packageName || version(candidate) != code ||
                                signer == null || signers(installed) != setOf(signer) || signers(candidate) != signers(installed)) {
                                result.error("signature", "APK package, version or signer differs from installed app", null)
                            } else if (Build.VERSION.SDK_INT >= 26 && !packageManager.canRequestPackageInstalls()) {
                                startActivity(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:" + packageName)))
                                result.success("permission")
                            } else {
                                val uri = FileProvider.getUriForFile(this, packageName + ".updates", file)
                                startActivity(Intent(Intent.ACTION_VIEW).setDataAndType(uri, "application/vnd.android.package-archive")
                                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
                                result.success("installer")
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("update_failed", "Unable to open Android installer", null)
            }
        }
    }
}
