package vn.appcontact.app_contact

import android.Manifest
import android.accounts.Account
import android.accounts.AccountManager
import android.app.Activity
import android.content.ContentProviderOperation
import android.content.ContentResolver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Email
import android.provider.ContactsContract.CommonDataKinds.Organization
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import android.provider.Settings
import android.telecom.TelecomManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {
    private val pickFileRequestCode = 4301
    private val callPermissionRequestCode = 4302
    private val simListPermissionRequestCode = 4303
    private val writeContactsPermissionRequestCode = 4304
    private var pendingFileResult: MethodChannel.Result? = null
    private var pendingCallPhone: String? = null
    private var pendingCallSimIndex: Int? = null
    private var pendingCallResult: MethodChannel.Result? = null
    private var pendingSimListResult: MethodChannel.Result? = null
    private var pendingInsertArgs: Map<String, String>? = null
    private var pendingUpdateArgs: Map<String, Any?>? = null
    private var pendingInsertResult: MethodChannel.Result? = null

    private var accountsChannel: MethodChannel? = null
    private val mainHandler = Handler(Looper.getMainLooper())
    private var contactsObserver: ContentObserver? = null
    private val notifyContactsChanged = Runnable {
        accountsChannel?.invokeMethod("contactsChanged", null)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app_contact/updater")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrEmpty()) {
                            result.error("INVALID_PATH", "APK path is empty", null)
                            return@setMethodCallHandler
                        }
                        try {
                            val file = File(path)
                            val uri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.error("INSTALL_ERROR", e.message, null)
                        }
                    }
                    "openZaloDirect" -> {
                        val phone = call.argument<String>("phone") ?: ""
                        if (phone.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val zaloUri = Uri.parse("https://zalo.me/$phone")
                            val intent = Intent(Intent.ACTION_VIEW, zaloUri).apply {
                                setPackage("com.zing.zalo")
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(true)
                        } catch (_: Exception) {
                            result.success(false)
                        }
                    }
                    "pickContactFile" -> {
                        pendingFileResult = result
                        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                            addCategory(Intent.CATEGORY_OPENABLE)
                            type = "*/*"
                            putExtra(
                                Intent.EXTRA_MIME_TYPES,
                                arrayOf(
                                    "text/vcard",
                                    "text/x-vcard",
                                    "text/csv",
                                    "text/comma-separated-values",
                                    "text/plain"
                                )
                            )
                        }
                        startActivityForResult(intent, pickFileRequestCode)
                    }
                    "callDirect" -> {
                        val phone = call.argument<String>("phone") ?: ""
                        val simIndex = call.argument<Int>("simIndex")
                        if (phone.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED) {
                            result.success(placeDirectCall(phone, simIndex))
                        } else {
                            pendingCallPhone = phone
                            pendingCallSimIndex = simIndex
                            pendingCallResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.CALL_PHONE),
                                callPermissionRequestCode
                            )
                        }
                    }
                    "getAvailableSims" -> {
                        if (ContextCompat.checkSelfPermission(this, Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED) {
                            result.success(readAvailableSims())
                        } else {
                            pendingSimListResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.READ_PHONE_STATE),
                                simListPermissionRequestCode
                            )
                        }
                    }
                    else -> result.notImplemented()
                }
            }

        // ---- Native Account Bridge (Google / Exchange / Office 365 / Outlook synced on device) ----
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "app_contact/accounts")
        accountsChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getSyncedContacts" -> runInBackground(result) { querySyncedContacts() }
                "getAccounts" -> runInBackground(result) { queryAccounts() }
                "getAuthenticatorTypes" -> {
                    try {
                        val types = AccountManager.get(this).authenticatorTypes.map { it.type }
                        result.success(types)
                    } catch (e: Exception) {
                        result.success(emptyList<String>())
                    }
                }
                "openAddAccount" -> {
                    val types = call.argument<List<String>>("types")
                    result.success(openAddAccount(types))
                }
                "openSyncSettings" -> {
                    result.success(startSafely(Intent(Settings.ACTION_SYNC_SETTINGS)))
                }
                "requestSync" -> {
                    val list = call.argument<List<Map<String, String>>>("accounts") ?: emptyList()
                    var count = 0
                    for (item in list) {
                        val name = item["name"] ?: continue
                        val type = item["type"] ?: continue
                        try {
                            val extras = Bundle().apply {
                                putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
                                putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
                            }
                            ContentResolver.requestSync(
                                Account(name, type),
                                ContactsContract.AUTHORITY,
                                extras
                            )
                            count++
                        } catch (_: Exception) {
                        }
                    }
                    result.success(count)
                }
                "isPackageInstalled" -> {
                    val pkg = call.argument<String>("package") ?: ""
                    result.success(packageManager.getLaunchIntentForPackage(pkg) != null)
                }
                "launchPackage" -> {
                    val pkg = call.argument<String>("package") ?: ""
                    val intent = packageManager.getLaunchIntentForPackage(pkg)
                    result.success(intent != null && startSafely(intent))
                }
                "insertSystemContact" -> {
                    val accountName = call.argument<String>("accountName") ?: ""
                    val accountType = call.argument<String>("accountType") ?: ""
                    val name = call.argument<String>("name") ?: ""
                    val phone = call.argument<String>("phone") ?: ""
                    val email = call.argument<String>("email") ?: ""
                    val args = mapOf(
                        "accountName" to accountName,
                        "accountType" to accountType,
                        "name" to name,
                        "phone" to phone,
                        "email" to email
                    )
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
                        runInBackground(result) { performInsertSystemContact(args) }
                    } else {
                        pendingInsertArgs = args
                        pendingInsertResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.WRITE_CONTACTS),
                            writeContactsPermissionRequestCode
                        )
                    }
                }
                "updateSystemContact" -> {
                    val rawId = (call.argument<Number>("rawId"))?.toLong()
                    if (rawId == null) {
                        result.success(null)
                        return@setMethodCallHandler
                    }
                    val args = mapOf<String, Any?>(
                        "rawId" to rawId,
                        "name" to (call.argument<String>("name") ?: ""),
                        "phones" to (call.argument<List<String>>("phones") ?: emptyList<String>()),
                        "emails" to (call.argument<List<String>>("emails") ?: emptyList<String>()),
                        "title" to (call.argument<String>("title") ?: ""),
                        "department" to (call.argument<String>("department") ?: "")
                    )
                    if (ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_CONTACTS) == PackageManager.PERMISSION_GRANTED) {
                        runInBackground(result) { performUpdateSystemContact(args) }
                    } else {
                        pendingUpdateArgs = args
                        pendingInsertResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.WRITE_CONTACTS),
                            writeContactsPermissionRequestCode
                        )
                    }
                }
                else -> result.notImplemented()
            }
        }

        registerContactsObserver()
    }

    private fun runInBackground(result: MethodChannel.Result, block: () -> Any?) {
        Thread {
            try {
                val value = block()
                mainHandler.post { result.success(value) }
            } catch (e: SecurityException) {
                mainHandler.post { result.error("PERMISSION_DENIED", e.message, null) }
            } catch (e: Exception) {
                mainHandler.post { result.error("QUERY_ERROR", e.message, null) }
            }
        }.start()
    }

    private fun startSafely(intent: Intent): Boolean {
        return try {
            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(intent)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun openAddAccount(types: List<String>?): Boolean {
        val intent = Intent(Settings.ACTION_ADD_ACCOUNT)
        if (!types.isNullOrEmpty()) {
            intent.putExtra(Settings.EXTRA_ACCOUNT_TYPES, types.toTypedArray())
        }
        if (startSafely(intent)) return true
        // Fallback: generic add-account screen, then the Accounts settings page.
        if (startSafely(Intent(Settings.ACTION_ADD_ACCOUNT))) return true
        return startSafely(Intent(Settings.ACTION_SYNC_SETTINGS))
    }

    /** Reads every non-deleted raw contact together with its owning system account. */
    private fun querySyncedContacts(): List<Map<String, Any?>> {
        val byRaw = LinkedHashMap<Long, HashMap<String, Any?>>()

        contentResolver.query(
            ContactsContract.RawContacts.CONTENT_URI,
            arrayOf(
                ContactsContract.RawContacts._ID,
                ContactsContract.RawContacts.ACCOUNT_NAME,
                ContactsContract.RawContacts.ACCOUNT_TYPE,
                ContactsContract.RawContacts.DISPLAY_NAME_PRIMARY
            ),
            "${ContactsContract.RawContacts.DELETED}=0",
            null,
            null
        )?.use { c ->
            val iId = c.getColumnIndexOrThrow(ContactsContract.RawContacts._ID)
            val iName = c.getColumnIndexOrThrow(ContactsContract.RawContacts.ACCOUNT_NAME)
            val iType = c.getColumnIndexOrThrow(ContactsContract.RawContacts.ACCOUNT_TYPE)
            val iDisplay = c.getColumnIndexOrThrow(ContactsContract.RawContacts.DISPLAY_NAME_PRIMARY)
            while (c.moveToNext()) {
                val id = c.getLong(iId)
                byRaw[id] = hashMapOf(
                    "rawId" to id,
                    "accountName" to c.getString(iName),
                    "accountType" to c.getString(iType),
                    "name" to c.getString(iDisplay)
                )
            }
        }

        if (byRaw.isEmpty()) return emptyList()

        val groupTitles = HashMap<String, String>()
        contentResolver.query(
            ContactsContract.Groups.CONTENT_URI,
            arrayOf(ContactsContract.Groups._ID, ContactsContract.Groups.TITLE, ContactsContract.Groups.SYSTEM_ID),
            "${ContactsContract.Groups.DELETED}=0",
            null,
            null
        )?.use { gc ->
            while (gc.moveToNext()) {
                val gid = gc.getString(0) ?: continue
                val title = gc.getString(1)?.trim() ?: ""
                val sysId = gc.getString(2)
                if (title.isNotEmpty() && sysId == null && !title.equals("My Contacts", true) && !title.equals("Starred in Android", true)) {
                    groupTitles[gid] = title
                }
            }
        }

        contentResolver.query(
            ContactsContract.Data.CONTENT_URI,
            arrayOf(
                ContactsContract.Data.RAW_CONTACT_ID,
                ContactsContract.Data.MIMETYPE,
                ContactsContract.Data.DATA1,
                ContactsContract.Data.DATA2,
                ContactsContract.Data.DATA4,
                ContactsContract.Data.DATA5
            ),
            "${ContactsContract.Data.MIMETYPE} IN (?,?,?,?,?,?,?,?,?)",
            arrayOf(
                ContactsContract.CommonDataKinds.Website.CONTENT_ITEM_TYPE,
                Phone.CONTENT_ITEM_TYPE,
                Email.CONTENT_ITEM_TYPE,
                Organization.CONTENT_ITEM_TYPE,
                ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE,
                ContactsContract.CommonDataKinds.Event.CONTENT_ITEM_TYPE,
                ContactsContract.CommonDataKinds.Nickname.CONTENT_ITEM_TYPE,
                ContactsContract.CommonDataKinds.StructuredPostal.CONTENT_ITEM_TYPE,
                ContactsContract.CommonDataKinds.GroupMembership.CONTENT_ITEM_TYPE
            ),
            null
        )?.use { c ->
            val iRaw = c.getColumnIndexOrThrow(ContactsContract.Data.RAW_CONTACT_ID)
            val iMime = c.getColumnIndexOrThrow(ContactsContract.Data.MIMETYPE)
            val iD1 = c.getColumnIndexOrThrow(ContactsContract.Data.DATA1)
            val iD2 = c.getColumnIndexOrThrow(ContactsContract.Data.DATA2)
            val iD4 = c.getColumnIndexOrThrow(ContactsContract.Data.DATA4)
            val iD5 = c.getColumnIndexOrThrow(ContactsContract.Data.DATA5)
            while (c.moveToNext()) {
                val m = byRaw[c.getLong(iRaw)] ?: continue
                val d1 = c.getString(iD1)
                when (c.getString(iMime)) {
                    ContactsContract.CommonDataKinds.Website.CONTENT_ITEM_TYPE ->
                        if (d1 != null && (d1.startsWith("https://m.me/") || d1.startsWith("https://line.me/ti/p/"))) addValue(m, "profiles", d1)
                    Phone.CONTENT_ITEM_TYPE ->
                        if (!d1.isNullOrBlank()) addValue(m, "phones", d1)
                    Email.CONTENT_ITEM_TYPE ->
                        if (!d1.isNullOrBlank()) addValue(m, "emails", d1)
                    Organization.CONTENT_ITEM_TYPE -> {
                        if (m["company"] == null) m["company"] = d1
                        if (m["title"] == null) m["title"] = c.getString(iD4)
                        if (m["department"] == null) m["department"] = c.getString(iD5)
                    }
                    ContactsContract.CommonDataKinds.Note.CONTENT_ITEM_TYPE ->
                        if (!d1.isNullOrBlank() && m["note"] == null) m["note"] = d1.trim()
                    ContactsContract.CommonDataKinds.Event.CONTENT_ITEM_TYPE ->
                        if (!d1.isNullOrBlank() && c.getInt(iD2) == ContactsContract.CommonDataKinds.Event.TYPE_BIRTHDAY && m["birthday"] == null) {
                            m["birthday"] = d1.trim()
                        }
                    ContactsContract.CommonDataKinds.Nickname.CONTENT_ITEM_TYPE ->
                        if (!d1.isNullOrBlank() && m["nickname"] == null) m["nickname"] = d1.trim()
                    ContactsContract.CommonDataKinds.StructuredPostal.CONTENT_ITEM_TYPE ->
                        if (!d1.isNullOrBlank() && m["address"] == null) m["address"] = d1.trim()
                    ContactsContract.CommonDataKinds.GroupMembership.CONTENT_ITEM_TYPE -> {
                        val label = if (d1 != null) groupTitles[d1] else null
                        if (label != null) addValue(m, "labels", label)
                    }
                }
            }
        }

        return byRaw.values.toList()
    }

    @Suppress("UNCHECKED_CAST")
    private fun addValue(m: HashMap<String, Any?>, key: String, value: String) {
        (m.getOrPut(key) { mutableListOf<String>() } as MutableList<String>).add(value)
    }

    /** Lists system accounts (with the number of contacts each one syncs). */
    private fun queryAccounts(): List<Map<String, Any?>> {
        val counts = LinkedHashMap<String, Int>()
        val names = HashMap<String, Pair<String?, String?>>()

        contentResolver.query(
            ContactsContract.RawContacts.CONTENT_URI,
            arrayOf(
                ContactsContract.RawContacts.ACCOUNT_NAME,
                ContactsContract.RawContacts.ACCOUNT_TYPE
            ),
            "${ContactsContract.RawContacts.DELETED}=0",
            null,
            null
        )?.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(0)
                val type = c.getString(1)
                val key = "${type ?: ""}|${name ?: ""}"
                counts[key] = (counts[key] ?: 0) + 1
                names[key] = Pair(name, type)
            }
        }

        try {
            for (acc in AccountManager.get(this).accounts) {
                val key = "${acc.type}|${acc.name}"
                if (!counts.containsKey(key)) {
                    counts[key] = 0
                    names[key] = Pair(acc.name, acc.type)
                }
            }
        } catch (_: Exception) {
        }

        return counts.map { (key, count) ->
            val pair = names[key]
            mapOf(
                "name" to pair?.first,
                "type" to pair?.second,
                "count" to count
            )
        }
    }

    private fun registerContactsObserver() {
        try {
            val observer = object : ContentObserver(mainHandler) {
                override fun onChange(selfChange: Boolean) {
                    // Debounce: account syncs write contacts in many small batches.
                    mainHandler.removeCallbacks(notifyContactsChanged)
                    mainHandler.postDelayed(notifyContactsChanged, 2500)
                }
            }
            contentResolver.registerContentObserver(
                ContactsContract.Contacts.CONTENT_URI,
                true,
                observer
            )
            contactsObserver = observer
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        mainHandler.removeCallbacks(notifyContactsChanged)
        contactsObserver?.let {
            try {
                contentResolver.unregisterContentObserver(it)
            } catch (_: Exception) {
            }
        }
        contactsObserver = null
        accountsChannel = null
        super.onDestroy()
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == pickFileRequestCode) {
            val cb = pendingFileResult
            pendingFileResult = null
            if (cb == null) return

            if (resultCode != Activity.RESULT_OK || data?.data == null) {
                cb.success(null)
                return
            }

            try {
                val uri = data.data!!
                val text = contentResolver.openInputStream(uri)?.bufferedReader(Charsets.UTF_8)
                    ?.use { it.readText() }
                cb.success(text)
            } catch (e: Exception) {
                cb.error("READ_ERROR", e.message, null)
            }
        }
    }

    private fun placeDirectCall(phone: String, simIndex: Int?): Boolean {
        val uri = Uri.parse("tel:${Uri.encode(phone)}")
        return try {
            val intent = Intent(Intent.ACTION_CALL, uri).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            if (simIndex != null &&
                ContextCompat.checkSelfPermission(this, Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED
            ) {
                val tm = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager
                val handles = tm?.callCapablePhoneAccounts
                if (handles != null && simIndex in handles.indices) {
                    intent.putExtra(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, handles[simIndex])
                }
            }
            startActivity(intent)
            true
        } catch (_: Exception) {
            startSafely(Intent(Intent.ACTION_DIAL, uri))
        }
    }

    private fun readAvailableSims(): List<Map<String, Any>> {
        return try {
            val tm = getSystemService(Context.TELECOM_SERVICE) as? TelecomManager ?: return emptyList()
            val handles = tm.callCapablePhoneAccounts
            handles.mapIndexed { idx, handle ->
                val rawLabel = try {
                    tm.getPhoneAccount(handle)?.label?.toString()?.trim()
                } catch (_: Exception) {
                    null
                }
                val label = if (!rawLabel.isNullOrEmpty()) "SIM ${idx + 1} · $rawLabel" else "SIM ${idx + 1}"
                mapOf("index" to idx, "label" to label)
            }
        } catch (_: Exception) {
            emptyList()
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        when (requestCode) {
            callPermissionRequestCode -> {
                val cb = pendingCallResult
                val phone = pendingCallPhone
                val simIndex = pendingCallSimIndex
                pendingCallResult = null
                pendingCallPhone = null
                pendingCallSimIndex = null
                if (cb == null || phone.isNullOrEmpty()) return
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (granted) {
                    cb.success(placeDirectCall(phone, simIndex))
                } else {
                    // Fallback to system dialer if user declined CALL_PHONE
                    val dialIntent = Intent(Intent.ACTION_DIAL, Uri.parse("tel:${Uri.encode(phone)}"))
                    cb.success(startSafely(dialIntent))
                }
            }
            simListPermissionRequestCode -> {
                val cb = pendingSimListResult
                pendingSimListResult = null
                if (cb == null) return
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                cb.success(if (granted) readAvailableSims() else emptyList<Map<String, Any>>())
            }
            writeContactsPermissionRequestCode -> {
                val cb = pendingInsertResult
                val insArgs = pendingInsertArgs
                val updArgs = pendingUpdateArgs
                pendingInsertResult = null
                pendingInsertArgs = null
                pendingUpdateArgs = null
                if (cb == null) return
                val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
                if (!granted) {
                    cb.error("PERMISSION_DENIED", "WRITE_CONTACTS denied", null)
                    return
                }
                if (insArgs != null) {
                    runInBackground(cb) { performInsertSystemContact(insArgs) }
                } else if (updArgs != null) {
                    runInBackground(cb) { performUpdateSystemContact(updArgs) }
                }
            }
        }
    }

    private fun performInsertSystemContact(args: Map<String, String>): String {
        val accountName = args["accountName"] ?: ""
        val accountType = args["accountType"] ?: ""
        val name = args["name"] ?: ""
        val phone = args["phone"] ?: ""
        val email = args["email"] ?: ""

        val ops = ArrayList<ContentProviderOperation>()
        val rawBuilder = ContentProviderOperation.newInsert(ContactsContract.RawContacts.CONTENT_URI)
        if (accountName.isNotEmpty() && accountType.isNotEmpty()) {
            rawBuilder
                .withValue(ContactsContract.RawContacts.ACCOUNT_NAME, accountName)
                .withValue(ContactsContract.RawContacts.ACCOUNT_TYPE, accountType)
        } else {
            rawBuilder
                .withValue(ContactsContract.RawContacts.ACCOUNT_NAME, null)
                .withValue(ContactsContract.RawContacts.ACCOUNT_TYPE, null)
        }
        ops.add(rawBuilder.build())

        if (name.isNotEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(ContactsContract.Data.MIMETYPE, StructuredName.CONTENT_ITEM_TYPE)
                    .withValue(StructuredName.DISPLAY_NAME, name)
                    .build()
            )
        }
        if (phone.isNotEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(ContactsContract.Data.MIMETYPE, Phone.CONTENT_ITEM_TYPE)
                    .withValue(Phone.NUMBER, phone)
                    .withValue(Phone.TYPE, Phone.TYPE_MOBILE)
                    .build()
            )
        }
        if (email.isNotEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(ContactsContract.Data.MIMETYPE, Email.CONTENT_ITEM_TYPE)
                    .withValue(Email.ADDRESS, email)
                    .withValue(Email.TYPE, Email.TYPE_WORK)
                    .build()
            )
        }

        val res = contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)
        val rawId = res.firstOrNull()?.uri?.lastPathSegment ?: System.currentTimeMillis().toString()

        if (accountName.isNotEmpty() && accountType.isNotEmpty()) {
            try {
                val extras = Bundle().apply {
                    putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
                    putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
                }
                ContentResolver.requestSync(
                    Account(accountName, accountType),
                    ContactsContract.AUTHORITY,
                    extras
                )
            } catch (_: Exception) {
            }
        }
        return rawId
    }

    @Suppress("UNCHECKED_CAST")
    private fun performUpdateSystemContact(args: Map<String, Any?>): String? {
        val rawId = (args["rawId"] as? Long) ?: return null
        val name = (args["name"] as? String)?.trim() ?: ""
        val phones = (args["phones"] as? List<String>) ?: emptyList()
        val emails = (args["emails"] as? List<String>) ?: emptyList()
        val title = (args["title"] as? String)?.trim() ?: ""
        val department = (args["department"] as? String)?.trim() ?: ""

        val ops = ArrayList<ContentProviderOperation>()
        ops.add(
            ContentProviderOperation.newDelete(ContactsContract.Data.CONTENT_URI)
                .withSelection(
                    "${ContactsContract.Data.RAW_CONTACT_ID}=? AND ${ContactsContract.Data.MIMETYPE} IN (?,?,?,?)",
                    arrayOf(
                        rawId.toString(),
                        StructuredName.CONTENT_ITEM_TYPE,
                        Phone.CONTENT_ITEM_TYPE,
                        Email.CONTENT_ITEM_TYPE,
                        Organization.CONTENT_ITEM_TYPE
                    )
                )
                .build()
        )
        if (name.isNotEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                    .withValue(ContactsContract.Data.MIMETYPE, StructuredName.CONTENT_ITEM_TYPE)
                    .withValue(StructuredName.DISPLAY_NAME, name)
                    .build()
            )
        }
        for ((i, ph) in phones.withIndex()) {
            val cleaned = ph.trim()
            if (cleaned.isEmpty()) continue
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                    .withValue(ContactsContract.Data.MIMETYPE, Phone.CONTENT_ITEM_TYPE)
                    .withValue(Phone.NUMBER, cleaned)
                    .withValue(Phone.TYPE, if (i == 0) Phone.TYPE_MOBILE else Phone.TYPE_WORK)
                    .build()
            )
        }
        for (em in emails) {
            val cleaned = em.trim()
            if (cleaned.isEmpty()) continue
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                    .withValue(ContactsContract.Data.MIMETYPE, Email.CONTENT_ITEM_TYPE)
                    .withValue(Email.ADDRESS, cleaned)
                    .withValue(Email.TYPE, Email.TYPE_WORK)
                    .build()
            )
        }
        if (title.isNotEmpty() || department.isNotEmpty()) {
            ops.add(
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValue(ContactsContract.Data.RAW_CONTACT_ID, rawId)
                    .withValue(ContactsContract.Data.MIMETYPE, Organization.CONTENT_ITEM_TYPE)
                    .withValue(Organization.TITLE, title)
                    .withValue(Organization.DEPARTMENT, department)
                    .build()
            )
        }
        contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)

        var syncedAccount = ""
        try {
            var accountName: String? = null
            var accountType: String? = null
            contentResolver.query(
                ContactsContract.RawContacts.CONTENT_URI,
                arrayOf(
                    ContactsContract.RawContacts.ACCOUNT_NAME,
                    ContactsContract.RawContacts.ACCOUNT_TYPE
                ),
                "${ContactsContract.RawContacts._ID}=?",
                arrayOf(rawId.toString()),
                null
            )?.use { c ->
                if (c.moveToFirst()) {
                    accountName = c.getString(0)
                    accountType = c.getString(1)
                }
            }
            if (!accountName.isNullOrEmpty() && !accountType.isNullOrEmpty()) {
                val extras = Bundle().apply {
                    putBoolean(ContentResolver.SYNC_EXTRAS_MANUAL, true)
                    putBoolean(ContentResolver.SYNC_EXTRAS_EXPEDITED, true)
                }
                ContentResolver.requestSync(
                    Account(accountName, accountType),
                    ContactsContract.AUTHORITY,
                    extras
                )
                syncedAccount = accountName!!
            }
        } catch (_: Exception) {
        }
        return syncedAccount
    }
}
