package az.playlumio.app;
import android.app.AlertDialog;
import android.os.Bundle;
import com.google.ads.mediation.admob.AdMobAdapter;
import android.os.Handler;
import android.os.Looper;
import android.util.Log;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import androidx.coordinatorlayout.widget.CoordinatorLayout;
import androidx.annotation.NonNull;
import com.getcapacitor.*;
import com.getcapacitor.annotation.CapacitorPlugin;
import com.google.android.gms.ads.*;
import com.google.android.gms.ads.interstitial.*;
import com.google.android.gms.ads.rewarded.*;
import com.google.android.ump.*;
import java.util.*;
import java.util.concurrent.atomic.AtomicBoolean;

/** Official test units by default; owned Play Lumi units require an explicit production build. Rewards are never granted by this plugin. */
@CapacitorPlugin(name="LumiNativeAds")
public class LumiAdsPlugin extends Plugin {
 private static final String INTERSTITIAL=BuildConfig.LUMI_TEST_ADS?"ca-app-pub-3940256099942544/1033173712":"ca-app-pub-3669039231023564/4759583563",REWARDED=BuildConfig.LUMI_TEST_ADS?"ca-app-pub-3940256099942544/5224354917":"ca-app-pub-3669039231023564/4384179040",BANNER=BuildConfig.LUMI_TEST_ADS?"ca-app-pub-3940256099942544/9214589741":"ca-app-pub-3669039231023564/3458864787";
 private final Handler handler=new Handler(Looper.getMainLooper());
 private final Map<String,Integer> counts=new HashMap<>(),attempts=new HashMap<>();
 private final Map<String,Runnable> retries=new HashMap<>();
 private final List<JSObject> recent=new ArrayList<>();
 private InterstitialAd interstitial;private RewardedAd rewarded;private AdView banner;
 private boolean initialized=false,initializing=false,showing=false,interLoading=false,rewardLoading=false,bannerWanted=false,foreground=true;
 private long interAt=0,rewardAt=0;private int originalMargin=0;private boolean marginSaved=false;private int reservedHeight=-1;private boolean bannerLoading=false;
 private ConsentInformation consent;
 private int generation=0;
 private boolean updatingPrivacy=false;
 private boolean fullScreenAllowed(){return LumiAdSafety.fullScreen(LumiAdSafety.age(getContext()));}
 private boolean allowed(){return initialized&&!updatingPrivacy&&foreground&&LumiAdSafety.age(getContext())!=LumiAdSafety.Age.UNSET&&consent!=null&&consent.canRequestAds();}
 private AdRequest request(){LumiAdSafety.apply();Bundle extras=new Bundle();extras.putString("npa","1");return new AdRequest.Builder().addNetworkExtrasBundle(AdMobAdapter.class,extras).build();}
 private void invalidate(){generation++;for(Runnable r:retries.values())handler.removeCallbacks(r);retries.clear();attempts.clear();interstitial=null;rewarded=null;interLoading=false;rewardLoading=false;bannerLoading=false;bannerLoaded=false;if(banner!=null){ViewGroup parent=(ViewGroup)banner.getParent();if(parent!=null)parent.removeView(banner);banner.destroy();banner=null;}}
 private void chooseAge(Runnable next){new AlertDialog.Builder(getActivity()).setTitle("Yaş qrupu").setItems(new String[]{"18 yaşdan aşağı","18 yaş və yuxarı","Bildirmək istəmirəm"},(dialog,index)->{LumiAdSafety.save(getContext(),index==0?LumiAdSafety.Age.MINOR:index==1?LumiAdSafety.Age.ADULT:LumiAdSafety.Age.UNKNOWN);next.run();}).setOnCancelListener(dialog->{LumiAdSafety.save(getContext(),LumiAdSafety.Age.UNKNOWN);next.run();}).show();}
 private void event(String format,String type,Integer code,String domain){JSObject e=new JSObject();e.put("format",format);e.put("event",type);e.put("at",System.currentTimeMillis());if(code!=null)e.put("code",code);if(domain!=null)e.put("domain",domain);String k=format+"."+type;counts.put(k,counts.getOrDefault(k,0)+1);recent.add(e);while(recent.size()>100)recent.remove(0);Log.i("LumiAds",e.toString());notifyListeners("adDiagnostic",e);}
 private void response(PluginCall call,boolean shown,boolean earned,String status){JSObject r=new JSObject();r.put("shown",shown);r.put("rewarded",earned);r.put("verified",false);r.put("testMode",BuildConfig.LUMI_TEST_ADS);r.put("status",status);call.resolve(r);}
 private void retry(String format,Runnable action){if(retries.containsKey(format))return;int n=Math.min(4,attempts.getOrDefault(format,0));attempts.put(format,n+1);long delay=Math.min(300000,30000L*(1L<<n));Runnable task=()->{retries.remove(format);if(allowed())action.run();};retries.put(format,task);handler.postDelayed(task,delay);event(format,"retry_scheduled",null,null);}
 private void preload(){if(!allowed())return;loadInterstitial();loadRewarded();if(bannerWanted)showBannerInternal();}
 private void loadInterstitial(){if(!allowed()||!fullScreenAllowed()||interLoading||showing)return;if(interstitial!=null&&System.currentTimeMillis()-interAt<3000000)return;final int epoch=generation;interLoading=true;event("interstitial","requested",null,null);InterstitialAd.load(getContext(),INTERSTITIAL,request(),new InterstitialAdLoadCallback(){@Override public void onAdLoaded(@NonNull InterstitialAd ad){if(epoch!=generation||!fullScreenAllowed())return;interLoading=false;interstitial=ad;interAt=System.currentTimeMillis();attempts.remove("interstitial");event("interstitial","loaded",null,null);}@Override public void onAdFailedToLoad(@NonNull LoadAdError e){if(epoch!=generation)return;interLoading=false;interstitial=null;event("interstitial",e.getCode()==3?"no_fill":"load_failed",e.getCode(),e.getDomain());retry("interstitial",()->loadInterstitial());}});}
 private void loadRewarded(){if(!allowed()||!fullScreenAllowed()||rewardLoading||showing)return;if(rewarded!=null&&System.currentTimeMillis()-rewardAt<3000000)return;final int epoch=generation;rewardLoading=true;event("rewarded","requested",null,null);RewardedAd.load(getContext(),REWARDED,request(),new RewardedAdLoadCallback(){@Override public void onAdLoaded(@NonNull RewardedAd ad){if(epoch!=generation||!fullScreenAllowed())return;rewardLoading=false;rewarded=ad;rewardAt=System.currentTimeMillis();attempts.remove("rewarded");event("rewarded","loaded",null,null);}@Override public void onAdFailedToLoad(@NonNull LoadAdError e){if(epoch!=generation)return;rewardLoading=false;rewarded=null;event("rewarded",e.getCode()==3?"no_fill":"load_failed",e.getCode(),e.getDomain());retry("rewarded",()->loadRewarded());}});}
 @PluginMethod public void initialize(PluginCall call){getActivity().runOnUiThread(()->{
 if(initializing||updatingPrivacy){response(call,false,false,"initializing");return;}
 if(initialized){preload();response(call,false,false,allowed()?"ready":"consent_required");return;}
 initializing=true;LumiAdSafety.apply();Runnable next=()->updateConsent(call);
 if(LumiAdSafety.age(getContext())==LumiAdSafety.Age.UNSET)chooseAge(next);else next.run();
 });}
 private void updateConsent(PluginCall call){
 updatingPrivacy=true;invalidate();LumiAdSafety.apply();final int epoch=generation;
 consent=UserMessagingPlatform.getConsentInformation(getContext());
 ConsentRequestParameters params=new ConsentRequestParameters.Builder().setTagForUnderAgeOfConsent(!fullScreenAllowed()).build();
 consent.requestConsentInfoUpdate(getActivity(),params,()->{if(epoch!=generation)return;UserMessagingPlatform.loadAndShowConsentFormIfRequired(getActivity(),error->{if(epoch!=generation)return;if(error!=null)event("consent","form_error",error.getErrorCode(),null);initializeSdk(call);});},error->{if(epoch!=generation)return;event("consent","update_error",error.getErrorCode(),null);initializeSdk(call);});
 }
 private void initializeSdk(PluginCall call){
 if(!consent.canRequestAds()){initializing=false;updatingPrivacy=false;response(call,false,false,"consent_required");return;}
 final int epoch=generation;LumiAdSafety.apply();MobileAds.initialize(getContext(),status->getActivity().runOnUiThread(()->{if(epoch!=generation)return;
 // This API requires initialization, so call it here before the first load.
 MobileAds.putPublisherFirstPartyIdEnabled(false);initialized=true;initializing=false;updatingPrivacy=false;
 event("sdk","initialized",null,null);preload();response(call,false,false,"ready");}));
 }
 @PluginMethod public void preload(PluginCall call){getActivity().runOnUiThread(()->{preload();response(call,false,false,allowed()?"preloading":"consent_required");});}
 @PluginMethod public void showInterstitial(PluginCall call){getActivity().runOnUiThread(()->{if(!fullScreenAllowed()){response(call,false,false,"age_restricted");return;}String placement=call.getString("placement");if(!"natural_break".equals(placement)&&!"mid_game".equals(placement)){response(call,false,false,"placement_required");return;}if(System.currentTimeMillis()-getContext().getSharedPreferences("lumi-ad-policy",0).getLong("interstitial_last",0)<90000){response(call,false,false,"cooldown");return;}if(!allowed()||showing||interstitial==null||System.currentTimeMillis()-interAt>=3000000){event("interstitial","not_ready",null,null);preload();response(call,false,false,"not_ready");return;}showing=true;if(banner!=null)banner.setVisibility(View.INVISIBLE);InterstitialAd ad=interstitial;interstitial=null;AtomicBoolean done=new AtomicBoolean();ad.setFullScreenContentCallback(new FullScreenContentCallback(){private void finish(boolean shown){if(done.compareAndSet(false,true)){showing=false;event("interstitial",shown?"dismissed":"show_failed",null,null);response(call,shown,false,shown?"dismissed":"failed");preload();}}@Override public void onAdShowedFullScreenContent(){getContext().getSharedPreferences("lumi-ad-policy",0).edit().putLong("interstitial_last",System.currentTimeMillis()).apply();event("interstitial","shown",null,null);}@Override public void onAdImpression(){event("interstitial","impression",null,null);}@Override public void onAdDismissedFullScreenContent(){finish(true);}@Override public void onAdFailedToShowFullScreenContent(@NonNull AdError e){event("interstitial","show_error",e.getCode(),e.getDomain());finish(false);}});ad.show(getActivity());});}
 @PluginMethod public void showRewarded(PluginCall call){getActivity().runOnUiThread(()->{if(!fullScreenAllowed()){response(call,false,false,"age_restricted");return;}String user=call.getString("userId"),nonce=call.getString("customData");if(user==null||nonce==null||!user.matches("[a-fA-F0-9-]{36}")||!nonce.matches("[a-fA-F0-9-]{36}")){response(call,false,false,"verification_required");return;}if(!allowed()||showing||rewarded==null||System.currentTimeMillis()-rewardAt>=3000000){event("rewarded","not_ready",null,null);preload();response(call,false,false,"not_ready");return;}RewardedAd ad=rewarded;rewarded=null;showing=true;if(banner!=null)banner.setVisibility(View.INVISIBLE);ad.setServerSideVerificationOptions(new ServerSideVerificationOptions.Builder().setUserId(user).setCustomData(nonce).build());AtomicBoolean earned=new AtomicBoolean(),done=new AtomicBoolean();ad.setFullScreenContentCallback(new FullScreenContentCallback(){private void finish(boolean shown){if(done.compareAndSet(false,true)){showing=false;event("rewarded",shown?"dismissed":"show_failed",null,null);response(call,shown,shown&&earned.get(),shown?"dismissed":"failed");preload();}}@Override public void onAdShowedFullScreenContent(){event("rewarded","shown",null,null);}@Override public void onAdImpression(){event("rewarded","impression",null,null);}@Override public void onAdDismissedFullScreenContent(){finish(true);}@Override public void onAdFailedToShowFullScreenContent(@NonNull AdError e){event("rewarded","show_error",e.getCode(),e.getDomain());finish(false);}});ad.show(getActivity(),item->{earned.set(true);event("rewarded","sdk_reward_pending_ssv",null,null);});});}
 private boolean bannerLoaded=false;
 private void showBannerInternal(){
  if(!bannerWanted||!allowed()||showing){if(banner!=null)banner.setVisibility(View.INVISIBLE);return;}
  if(banner!=null)banner.setVisibility(View.VISIBLE);
  if(!allowed()||bannerLoading||bannerLoaded||retries.containsKey("banner"))return;
  if(banner==null){
   FrameLayout slot=getActivity() instanceof MainActivity?((MainActivity)getActivity()).getLumiBannerSlot():null;
   if(slot==null){event("banner","layout_unavailable",null,null);return;}
   int width=(int)((slot.getWidth()-slot.getPaddingLeft()-slot.getPaddingRight())/getContext().getResources().getDisplayMetrics().density);
   if(width<250){handler.postDelayed(()->showBannerInternal(),500);return;}
   AdSize size=AdSize.getCurrentOrientationAnchoredAdaptiveBannerAdSize(getContext(),width);
   int h=size.getHeightInPixels(getContext());
   if(h>MainActivity.bannerSlotPx(getContext())||h<=0){event("banner","adaptive_slot_fallback",null,null);size=AdSize.BANNER;h=size.getHeightInPixels(getContext());}
   banner=new AdView(getContext());banner.setAdUnitId(BANNER);banner.setAdSize(size);
   slot.addView(banner,new FrameLayout.LayoutParams(size.getWidthInPixels(getContext()),h,Gravity.BOTTOM|Gravity.CENTER_HORIZONTAL));
   final int epoch=generation;banner.setAdListener(new AdListener(){
    @Override public void onAdLoaded(){if(epoch!=generation)return;bannerLoading=false;bannerLoaded=true;attempts.remove("banner");banner.bringToFront();banner.setVisibility(bannerWanted&&allowed()&&!showing?View.VISIBLE:View.INVISIBLE);event("banner","loaded",null,null);}
    @Override public void onAdFailedToLoad(@NonNull LoadAdError e){if(epoch!=generation)return;bannerLoading=false;bannerLoaded=false;event("banner",e.getCode()==3?"no_fill":"load_failed",e.getCode(),e.getDomain());Log.w("LumiAds","Banner load: "+e.getCode()+" "+e.getDomain()+" "+e.getMessage());retry("banner",()->showBannerInternal());}
    @Override public void onAdImpression(){event("banner","impression",null,null);}
    @Override public void onAdClicked(){event("banner","clicked",null,null);}
   });
  }
  bannerLoading=true;event("banner","requested",null,null);banner.loadAd(request());
 }
 @PluginMethod public void showBanner(PluginCall call){getActivity().runOnUiThread(()->{bannerWanted=true;showBannerInternal();response(call,false,false,allowed()?"banner_requested":"consent_required");});}
 @PluginMethod public void hideBanner(PluginCall call){getActivity().runOnUiThread(()->{bannerWanted=false;if(banner!=null)banner.setVisibility(View.INVISIBLE);response(call,false,false,"banner_hidden");});}
 @PluginMethod public void privacyOptions(PluginCall call){getActivity().runOnUiThread(()->{
 if(initializing||updatingPrivacy||showing){response(call,false,false,"busy");return;}
 new AlertDialog.Builder(getActivity()).setTitle("Reklam məxfiliyi").setItems(new String[]{"Yaş qrupunu dəyiş","Məxfilik seçimləri"},(dialog,index)->{
 updatingPrivacy=true;invalidate();
 if(index==0){chooseAge(()->{initializing=true;updateConsent(call);});return;}
 if(consent==null){updatingPrivacy=false;response(call,false,false,"unavailable");return;}
 UserMessagingPlatform.showPrivacyOptionsForm(getActivity(),error->{updatingPrivacy=false;if(error!=null)event("consent","options_error",error.getErrorCode(),null);LumiAdSafety.apply();preload();response(call,false,false,error==null?"updated":"unavailable");});
 }).setOnCancelListener(dialog->response(call,false,false,"cancelled")).show();
 });}
 @PluginMethod public void diagnostics(PluginCall call){getActivity().runOnUiThread(()->{JSObject r=new JSObject(),c=new JSObject();for(Map.Entry<String,Integer> item:counts.entrySet())c.put(item.getKey(),item.getValue());r.put("counts",c);r.put("events",new JSArray(recent));r.put("testMode",BuildConfig.LUMI_TEST_ADS);r.put("rewardedUnit",REWARDED);r.put("debug",BuildConfig.DEBUG);r.put("initialized",initialized);r.put("bannerSlotDp",90);r.put("bannerVisible",banner!=null&&banner.isShown());r.put("bannerWanted",bannerWanted);r.put("bannerLoaded",bannerLoaded);r.put("canRequestAds",consent!=null&&consent.canRequestAds());r.put("agePolicy",LumiAdSafety.age(getContext()).name());r.put("fullScreenAllowed",fullScreenAllowed());r.put("maxAdContentRating","G");r.put("personalizedAds",false);r.put("interstitialReady",interstitial!=null);r.put("rewardedReady",rewarded!=null);call.resolve(r);});}
 @Override protected void handleOnPause(){foreground=false;if(banner!=null)banner.pause();for(Runnable r:retries.values())handler.removeCallbacks(r);retries.clear();}
 @Override protected void handleOnResume(){foreground=true;if(banner!=null)banner.resume();preload();if(bannerWanted)showBannerInternal();}
 @Override protected void handleOnDestroy(){foreground=false;bannerWanted=false;generation++;handler.removeCallbacksAndMessages(null);retries.clear();interstitial=null;rewarded=null;if(banner!=null){banner.destroy();banner=null;}}
}

