package `in`.vedant.aftercall

import android.app.*
import android.app.job.*
import android.content.*
import android.os.Build
import android.provider.MediaStore
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.time.Instant

private val audio = MediaStore.Audio.Media.EXTERNAL_CONTENT_URI
private val Context.store get() = getSharedPreferences("notes", Context.MODE_PRIVATE)
private const val folder = "Music/Recordings/Call Recordings/"
private val worker = java.util.concurrent.Executors.newSingleThreadExecutor()

private fun Context.schedule() {
    if (!store.contains("since")) return
    val component = ComponentName(this, Watch::class.java)
    val job = JobInfo.Builder(41, component)
        .addTriggerContentUri(JobInfo.TriggerContentUri(audio,1))
        .setTriggerContentUpdateDelay(2000).setTriggerContentMaxDelay(8000).build()
    getSystemService(JobScheduler::class.java).schedule(job)
}

private fun Context.cloudFile()=java.io.File(noBackupFilesDir,"host.json")

private fun Context.scan() {
    val since = store.getLong("since",-1)
    if (since < 0) return
    var failure:String?=null
    try {
        val columns = arrayOf("_id","_display_name","date_added","_size")
        contentResolver.query(audio, columns,
            "relative_path=? AND date_added>? AND is_pending=0 AND _display_name LIKE ?",
            arrayOf(folder,since.toString(),"%.mp3"),"date_added ASC")?.use { rows ->
            while(rows.moveToNext()){
                val id=rows.getLong(0)
                val stamp=rows.getLong(2)
                val key="call:$stamp:$id"
                if(store.contains(key) || rows.getLong(3)==0L) continue
                try {
                val cloud=store.getBoolean("cloud",false)
                val config=if(cloud) JSONObject(cloudFile().readText()) else null
                val host=config?.getString("host")?:"http://127.0.0.1:8000"
                if(cloud){
                    require(Regex("https://[a-z0-9-]+[.]vercel[.]app").matches(host))
                    if(rows.getLong(3)>4000000) error("Over 4 MB. Switch to USB to process this recording.")
                }
                if(rows.getLong(3)>12000000) error("Recording exceeds 12 MB")
                val uri=ContentUris.withAppendedId(audio,id)
                val bytes=contentResolver.openInputStream(uri)!!.use { it.readBytes() }
                if(bytes.size.toLong()!=rows.getLong(3)) error("Recording still saving. Retry.")
                if(store.getLong("since",-1)!=since) return
                val date=Instant.ofEpochSecond(stamp).atZone(java.time.ZoneId.systemDefault()).toOffsetDateTime()
                val param=java.net.URLEncoder.encode(date.toString(),"UTF-8")
                val conn=URL("$host/notes?recorded=$param").openConnection() as HttpURLConnection
                val result=try {
                    conn.instanceFollowRedirects=false
                    if(config!=null) conn.setRequestProperty("Authorization","Bearer "+config.getString("token"))
                    conn.connectTimeout=15000
                    conn.readTimeout=90000
                    conn.doOutput=true
                    conn.setRequestProperty("Content-Type","audio/mpeg")
                    if(store.getBoolean("cloud",false)!=cloud) return
                    conn.outputStream.use{it.write(bytes)}
                    if(conn.responseCode!=200) error("Backend error ${conn.responseCode}. Check server and API key.")
                    JSONObject(conn.inputStream.bufferedReader().use{it.readText()})
                } finally { conn.disconnect() }
                if(store.getLong("since",-1)!=since) return
                result.put("title",rows.getString(1).removeSuffix(".mp3")).put("date",date.toString())
                store.edit().putString(key,result.toString()).commit()
                val manager=getSystemService(NotificationManager::class.java)
                manager.createNotificationChannel(NotificationChannel("ready","Call notes",3))
                val open=PendingIntent.getActivity(this,0,Intent(this,MainActivity::class.java),PendingIntent.FLAG_IMMUTABLE)
                manager.notify(id.toInt(), Notification.Builder(this,"ready").setSmallIcon(android.R.drawable.ic_dialog_info)
                    .setContentTitle("Your call notes are ready").setContentIntent(open).setAutoCancel(true).build())
                } catch (e:Exception) {
                    failure=if(e is java.io.IOException) (if(store.getBoolean("cloud",false)) "Cloud unavailable. Check internet connection." else "Backend unavailable. Check USB and FastAPI.") else e.message ?: "Could not process recording."
                }
            }
        }
        if(store.getLong("since",-1)==since) store.edit().putString("error",failure).apply()
    } catch(e:Exception){
        store.edit().putString("error",if(e is java.io.IOException) "Check USB connection and FastAPI, then retry." else e.message).apply()
    }
}

// User-started, bounded transfer session. Never records audio.
class SyncSession:Service(){
    companion object { @Volatile var running=false }
    private val main = android.os.Handler(android.os.Looper.getMainLooper())
    private var until=0L
    private var interval=5000L
    private val poll=object:Runnable {
        override fun run(){
            if(!store.contains("since") || System.currentTimeMillis()>=until){stopSelf();return}
            worker.execute {
                if(until>System.currentTimeMillis()) applicationContext.scan()
                main.post {
                    interval=if(store.contains("error")) minOf(60000L,interval*2) else 5000L
                    if(until>0) main.postDelayed(this,interval)
                }
            }
        }
    }
    override fun onBind(intent:Intent?)=null
    override fun onStartCommand(intent:Intent?,flags:Int,id:Int):Int{
        if(intent?.action=="end"){stopSelf();return START_NOT_STICKY}
        val nm=getSystemService(NotificationManager::class.java)
        nm.createNotificationChannel(NotificationChannel("session","Live sync",2))
        val stop=PendingIntent.getService(this,9,Intent(this,SyncSession::class.java).setAction("end"),PendingIntent.FLAG_IMMUTABLE)
        val n=Notification.Builder(this,"session").setSmallIcon(android.R.drawable.ic_popup_sync)
            .setContentTitle("AfterCall · Live sync").setContentText("Checking for new recordings for 30 minutes")
            .setOngoing(true).addAction(Notification.Action.Builder(null,"End live sync",stop).build()).build()
        startForeground(77,n)
        running=true
        until=System.currentTimeMillis()+1800000
        store.edit().putLong("liveUntil",until).apply()
        main.post(poll)
        main.postDelayed({stopSelf()},1800000)
        return START_NOT_STICKY
    }
    override fun onDestroy(){
        running=false;until=0L
        main.removeCallbacksAndMessages(null)
        store.edit().remove("liveUntil").apply()
        super.onDestroy()
    }
    override fun onTimeout(startId:Int,fgsType:Int){stopSelf()}
}

class Watch: JobService(){
    override fun onStartJob(params:JobParameters):Boolean {
        worker.execute {
            scan()
            android.os.Handler(mainLooper).post { jobFinished(params,false); schedule() }
        }
        return true
    }
    override fun onStopJob(params:JobParameters)=true
}

class MainActivity:FlutterActivity(){
    // Fast path while the process is alive. JobScheduler covers cold starts.
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())

    private val check = Runnable { worker.execute { applicationContext.scan() } }
    private val observer = object: android.database.ContentObserver(handler) {
        override fun onChange(selfChange:Boolean) {
            if(!store.contains("since")) return
            handler.removeCallbacks(check)
            handler.postDelayed(check,1800)
        }
    }
    override fun onDestroy(){
        contentResolver.unregisterContentObserver(observer)
        handler.removeCallbacks(check)
        super.onDestroy()
    }
    private var player: android.media.MediaPlayer? = null
    private fun releaseAudio(){ player?.release(); player=null }
    override fun onPause(){releaseAudio(); super.onPause()}
    private val permission get()=if(Build.VERSION.SDK_INT>=33) "android.permission.READ_MEDIA_AUDIO" else "android.permission.READ_EXTERNAL_STORAGE"
    override fun onRequestPermissionsResult(code:Int,permissions:Array<out String>,results:IntArray){
        super.onRequestPermissionsResult(code,permissions,results)
        if(code==91 && checkSelfPermission(permission)==0){
            store.edit().putLong("since",System.currentTimeMillis()/1000).apply()
            schedule()
        }
    }
    override fun onResume(){
        super.onResume()
        if(store.contains("since")) { schedule(); worker.execute { applicationContext.scan() } }
    }
    override fun configureFlutterEngine(engine:FlutterEngine){
        super.configureFlutterEngine(engine)
        if(!SyncSession.running) store.edit().remove("liveUntil").apply()
        contentResolver.registerContentObserver(audio,true,observer)
        MethodChannel(engine.dartExecutor.binaryMessenger,"aftercall").setMethodCallHandler { call,reply ->
            when(call.method){
                "release" -> {releaseAudio(); reply.success(null); return@setMethodCallHandler}
                "listen","position","toggle","seek" -> {
                    try {
                        if(call.method=="listen"){
                            releaseAudio()
                            val key = call.argument<String>("key")!!
                            require(key.startsWith("call:") && store.contains(key))
                            val uri=ContentUris.withAppendedId(audio,key.substringAfterLast(':').toLong())
                            player=android.media.MediaPlayer.create(this,uri)
                        }
                        val p=player?:error("Audio unavailable")
                        if(call.method=="toggle"){ if(p.isPlaying) p.pause() else p.start() }
                        if(call.method=="seek") p.seekTo(call.argument<Int>("ms")!!)
                        reply.success(listOf(p.currentPosition,p.duration,p.isPlaying))
                    } catch(e:Exception){ reply.error("audio","Recording unavailable",null) }
                    return@setMethodCallHandler
                }
                "cloud" -> if(cloudFile().exists()) store.edit().putBoolean("cloud",true).remove("error").apply()
                "local" -> store.edit().remove("cloud").remove("error").apply()
                "live" -> if(store.contains("since")) {
                    try {startForegroundService(Intent(this,SyncSession::class.java))}
                    catch(e:Exception){store.edit().putString("error","Live sync unavailable. Try again later.").apply()}
                }
                "endLive" -> stopService(Intent(this,SyncSession::class.java))
                "enable" -> requestPermissions(if(Build.VERSION.SDK_INT>=33) arrayOf(permission,"android.permission.POST_NOTIFICATIONS") else arrayOf(permission),91)
                "stop" -> {stopService(Intent(this,SyncSession::class.java));store.edit().remove("since").remove("error").apply();getSystemService(JobScheduler::class.java).cancel(41)}
                "clear" -> {stopService(Intent(this,SyncSession::class.java));store.edit().clear().apply();getSystemService(JobScheduler::class.java).cancel(41)}
                "save" -> store.edit().putString(call.argument<String>("key")!!,call.argument<String>("data")).apply()
                "retry" -> worker.execute {applicationContext.scan()}
            }
            reply.success(store.all + ("paired" to cloudFile().exists()))
        }
    }
}
