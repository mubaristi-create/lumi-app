package az.playlumio.app;
import android.os.Bundle;
import android.view.*;
import android.widget.FrameLayout;
import androidx.coordinatorlayout.widget.CoordinatorLayout;
import androidx.core.view.ViewCompat;
import androidx.core.view.WindowInsetsCompat;
import com.getcapacitor.BridgeActivity;
public class MainActivity extends BridgeActivity {
 private FrameLayout lumiBannerSlot;
 static int bannerSlotPx(android.content.Context c){return Math.round(90*c.getResources().getDisplayMetrics().density);}
 public FrameLayout getLumiBannerSlot(){return lumiBannerSlot;}
 @Override public void onCreate(Bundle state){registerPlugin(LumiAdsPlugin.class);registerPlugin(LumiAuthStoragePlugin.class);registerPlugin(LumiGameStoragePlugin.class);super.onCreate(state);
  getBridge().getWebView().getSettings().setDomStorageEnabled(true);
  View web=getBridge().getWebView();ViewGroup parent=(ViewGroup)web.getParent();ViewGroup.LayoutParams raw=web.getLayoutParams();
  final int baseMargin=raw instanceof ViewGroup.MarginLayoutParams?((ViewGroup.MarginLayoutParams)raw).bottomMargin:0;
  lumiBannerSlot=new FrameLayout(this);lumiBannerSlot.setClipChildren(false);lumiBannerSlot.setBackgroundColor(android.graphics.Color.rgb(16,6,9));
  if(parent instanceof CoordinatorLayout){CoordinatorLayout.LayoutParams p=new CoordinatorLayout.LayoutParams(-1,bannerSlotPx(this));p.gravity=Gravity.BOTTOM;parent.addView(lumiBannerSlot,p);}else if(parent instanceof FrameLayout){parent.addView(lumiBannerSlot,new FrameLayout.LayoutParams(-1,bannerSlotPx(this),Gravity.BOTTOM));}else return;
  if(raw instanceof ViewGroup.MarginLayoutParams){ViewGroup.MarginLayoutParams p=(ViewGroup.MarginLayoutParams)raw;p.bottomMargin=baseMargin+bannerSlotPx(this);web.setLayoutParams(p);}
  // Only system inset changes affect geometry; ad fill, load and visibility never do.
  ViewCompat.setOnApplyWindowInsetsListener(lumiBannerSlot,(v,insets)->{androidx.core.graphics.Insets bars=insets.getInsets(WindowInsetsCompat.Type.navigationBars()|WindowInsetsCompat.Type.displayCutout());ViewGroup.MarginLayoutParams slot=(ViewGroup.MarginLayoutParams)v.getLayoutParams();if(slot.bottomMargin!=bars.bottom){slot.bottomMargin=bars.bottom;v.setLayoutParams(slot);}v.setPadding(bars.left,0,bars.right,0);ViewGroup.MarginLayoutParams p=(ViewGroup.MarginLayoutParams)web.getLayoutParams();int bottom=baseMargin+bannerSlotPx(this)+bars.bottom;if(p.bottomMargin!=bottom){p.bottomMargin=bottom;web.setLayoutParams(p);}return insets;});ViewCompat.requestApplyInsets(lumiBannerSlot);
 }
}
